#!/usr/bin/env python3
"""Create a macOS team release from one clean commit. Never install or publish it."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ("Squirky", "AudioDriver", "Tests", "scripts", "browser-extension", "stream-deck",
           "Squirky.xcodeproj", "Squirky-Bridging-Header.h", "LICENSE", "NOTICE",
           "README.md", "SECURITY.md", "CONTRIBUTING.md", "CODE_OF_CONDUCT.md",
           "docs/project/TEAM-INSTALL.md", "docs/project/TEAM-MAINTENANCE.md",
           "docs/project/TEAM-PILOT.md", "docs/project/WORKSPACES.md", "docs/project/ACTIONS.md", "docs/project/STREAM-DECK-PLUGIN.md")
LICENSES = ("LICENSE", "NOTICE", "Squirky/MacshotCore/Macshot-GPL-3.0.txt",
            "AudioDriver/UNLICENSE", "AudioDriver/THIRD-PARTY-NOTICES.md")


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(*args, cwd=ROOT):
    subprocess.run(args, check=True, cwd=cwd)


def read(*args, cwd=ROOT):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def digest(file):
    h = hashlib.sha256()
    with file.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def hashes(folder):
    return {str(p.relative_to(folder)): digest(p) for p in sorted(folder.rglob("*")) if p.is_file()}


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")


def snapshot(folder):
    require(not read("git", "status", "--porcelain", "--untracked-files=all"),
            "Use a clean checkout. Commit or isolate pending changes before release.")
    commit = read("git", "rev-parse", "HEAD")
    # Reject links, private files and submodules before unpacking the snapshot.
    tree = read("git", "ls-tree", "-rz", commit, "--", *SOURCES)
    paths = set()
    for record in tree.split("\0"):
        if not record:
            continue
        meta, name = record.split("\t", 1)
        p = Path(name)
        paths.add(name)
        require(meta.split()[0] in ("100644", "100755") and
                not any(part in ("xcuserdata", ".DS_Store") or part.startswith(".env") for part in p.parts)
                and p.suffix.lower() not in (".p8", ".p12", ".pfx", ".pem", ".key", ".mobileprovision",
                                             ".keychain", ".keychain-db", ".provisionprofile")
                and "\n" not in name and "\r" not in name, "Rejected source entry " + name)
    for source in SOURCES:
        require(any(name == source or name.startswith(source + "/") for name in paths),
                "Missing required release file " + source)
    archive = folder.parent / "source.tar"
    run("git", "archive", "--format=tar", "--output", archive, commit, "--", *SOURCES)
    folder.mkdir()
    run("/usr/bin/tar", "-xf", archive, "-C", folder)
    for name in (*LICENSES, "scripts/verify-team.sh", "scripts/manage-team-install.sh",
                 "docs/project/TEAM-INSTALL.md", "docs/project/TEAM-MAINTENANCE.md",
                 "Squirky.xcodeproj/project.pbxproj"):
        require((folder / name).is_file(), "Missing required release file " + name)
    write_json(folder / "SOURCE-MANIFEST.json", {"commit": commit, "files_sha256": hashes(folder)})
    return commit


def identity(kind, team):
    policy = "codesigning" if kind == "Application" else "basic"
    names = read("/usr/bin/security", "find-identity", "-v", "-p", policy)
    pattern = r'"(Developer ID ' + kind + r': [^"\n]+ \(' + team + r'\))"'
    matches = re.findall(pattern, names)
    require(len(matches) == 1, f"Need exactly one valid Developer ID {kind} identity for {team}.")
    return matches[0]


def check_signature(bundle, team):
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", bundle)
    signature = subprocess.check_output(["/usr/bin/codesign", "-dv", "--verbose=4", bundle],
                                        stderr=subprocess.STDOUT, text=True)
    require("Authority=Developer ID Application:" in signature and
            f"TeamIdentifier={team}" in signature.splitlines() and "Timestamp=" in signature
            and "(runtime)" in signature, f"Unexpected identity, timestamp or runtime for {bundle.name}")


def notarize(item, work, profile):
    submission = item
    if item.is_dir():
        submission = work / "notarize.zip"
        run("/usr/bin/ditto", "-c", "-k", "--keepParent", item, submission)
    result = json.loads(read("xcrun", "notarytool", "submit", submission, "--wait", "--timeout", "45m",
                             "--output-format", "json", "--keychain-profile", profile))
    require(result.get("status") == "Accepted" and result.get("id"),
            f"Notarization failed for {item.name}. Review submission {result.get('id')}.")
    run("xcrun", "stapler", "staple", item)
    return result["id"]


def validate_ticket(item, team):
    run("xcrun", "stapler", "validate", item)
    if item.is_dir():
        check_signature(item, team)
        kind = "execute"
    else:
        status = read("/usr/sbin/pkgutil", "--check-signature", item)
        require(re.search(r"Developer ID Installer: .+ \(" + team + r"\)", status), "Wrong installer signer")
        kind = "install"
    run("/usr/sbin/spctl", "--assess", "--type", kind, "--verbose=2", item)


def build_app(args, work, src, release, signer):
    derived = work / "derived"
    run("xcodebuild", "-project", "Squirky.xcodeproj", "-scheme", "Squirky",
        "-configuration", "Release", "-destination", "generic/platform=macOS",
        "-derivedDataPath", derived, "ARCHS=arm64", "ONLY_ACTIVE_ARCH=NO",
        "ENABLE_HARDENED_RUNTIME=YES", "CODE_SIGN_STYLE=Manual",
        "DEVELOPMENT_TEAM=" + args.team, "CODE_SIGN_IDENTITY=" + signer,
        "OTHER_CODE_SIGN_FLAGS=--timestamp", "CURRENT_PROJECT_VERSION=" + str(args.build),
        "MARKETING_VERSION=" + args.version, "build", cwd=src)
    app = release / "Squirky.app"
    run("/usr/bin/ditto", derived / "Build/Products/Release/Squirky.app", app)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(info.get("CFBundleIdentifier") == "org.squirky.app" and
            info.get("CFBundleShortVersionString") == args.version and
            info.get("CFBundleVersion") == str(args.build), "App identity or version mismatch")
    require(read("/usr/bin/lipo", "-archs", app / "Contents/MacOS/Squirky") == "arm64",
            "Unexpected architecture")
    check_signature(app, args.team)
    return app


def build_audio(args, work, src, release, signer, installer):
    run("/usr/bin/env", "SQUIRKY_SIGN_IDENTITY=-", "/bin/bash", "scripts/build-audio-driver.sh", work / "audio", cwd=src)
    root = work / "payload"
    driver = root / "Library/Audio/Plug-Ins/HAL/SquirkyAudio.driver"
    driver.parent.mkdir(parents=True)
    run("/usr/bin/ditto", work / "audio/SquirkyAudio.driver", driver)
    info = plistlib.loads((driver / "Contents/Info.plist").read_bytes())
    require(info.get("CFBundleIdentifier") == "org.squirky.AudioDriver", "Unexpected HAL bundle")
    if args.submit:
        run("/usr/bin/codesign", "--force", "--options", "runtime", "--timestamp", "--sign", signer, driver)
        check_signature(driver, args.team)
    run("/usr/bin/codesign", "--verify", "--strict", driver)
    pkg = release / "Optional audio driver/SquirkyAudio.pkg"
    pkg.parent.mkdir(parents=True)
    run("/usr/bin/pkgbuild", "--root", root, "--ownership", "recommended", "--scripts",
        src / "scripts/installer-audio", "--identifier", "org.squirky.AudioDriver",
        "--version", str(args.build), "--install-location", "/",
        *(["--sign", installer, "--timestamp"] if args.submit else []), pkg)
    return pkg


def package(args, work, src, release, commit):
    signer = identity("Application", args.team)
    installer = identity("Installer", args.team) if args.with_audio else None
    release.mkdir()
    run("/usr/bin/ditto", "-c", "-k", "--keepParent", src, release / "Squirky-Corresponding-Source.zip")
    (release / "Licenses").mkdir()
    for name in LICENSES:
        shutil.copy2(src / name, release / "Licenses")
    shutil.copy2(src / "docs/project/TEAM-INSTALL.md", release / "START-HERE.md")
    for guide in ("TEAM-INSTALL.md", "TEAM-MAINTENANCE.md", "TEAM-PILOT.md", "WORKSPACES.md", "ACTIONS.md", "STREAM-DECK-PLUGIN.md"):
        shutil.copy2(src / "docs/project" / guide, release)
    shutil.copy2(src / "scripts/manage-team-install.sh", release)
    run("/bin/bash", "scripts/verify-team.sh", cwd=src)
    products = [build_app(args, work, src, release, signer)]
    if args.with_audio:
        products.append(build_audio(args, work, src, release, signer, installer))
    manifest = json.loads((src / "SOURCE-MANIFEST.json").read_text())
    require(all(digest(src / name) == value for name, value in manifest["files_sha256"].items()),
            "Build modified an exported source file.")
    tickets = {str(p.relative_to(release)): notarize(p, work, args.profile) for p in products}
    write_json(release / "RELEASE-MANIFEST.json", {
        "source_commit": commit, "distribution": "Developer ID", "team": args.team,
        "app_version": args.version, "build": args.build, "architecture": "arm64",
        "xcode": read("xcodebuild", "-version"), "notarization": tickets})
    checks = hashes(release)
    (release / "SHA256SUMS.txt").write_text("".join(f"{value}  {name}\n" for name, value in checks.items()))
    archive = work / (release.name + ".zip")
    run("/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", release, archive)
    # Assess the actual shipping bytes after extraction, including stapled tickets.
    run("/usr/bin/ditto", "-x", "-k", archive, work / "audit")
    unpacked = work / "audit" / release.name
    require(hashes(unpacked) == hashes(release), "Packaged files differ from the verified payload")
    for name in tickets:
        validate_ticket(unpacked / name, args.team)
    args.output.mkdir(parents=True, exist_ok=True)
    dest = args.output / archive.name
    with archive.open("rb") as original, dest.open("xb") as output:
        shutil.copyfileobj(original, output)
    expected = digest(archive)
    require(digest(dest) == expected, "Copy failed hash verification")
    with dest.with_suffix(".zip.sha256").open("x") as out:
        out.write(f"{expected}  {archive.name}\n")
    print("Validated local candidate", dest)


def public_dmg(args, work, src, label, commit):
    # Never reuse a personal installation or sign a candidate from a rehearsal.
    installer = identity("Installer", args.team) if args.submit and args.with_audio else None
    signer = identity("Application", args.team) if args.submit else "-"
    if args.submit:
        read("xcrun", "notarytool", "history", "--keychain-profile", args.profile, "--output-format", "json")
    run("/bin/bash", "scripts/verify-team.sh", cwd=src)
    stage = work / "image"
    stage.mkdir()
    app = stage / "Squirky.app"
    derived = work / "derived"
    run("xcodebuild", "-quiet", "-project", "Squirky.xcodeproj", "-scheme", "Squirky",
        "-configuration", "Release", "-destination", "generic/platform=macOS",
        "-derivedDataPath", derived, "ARCHS=arm64 x86_64", "ONLY_ACTIVE_ARCH=NO",
        "CODE_SIGNING_ALLOWED=NO", "CURRENT_PROJECT_VERSION=" + str(args.build),
        "MARKETING_VERSION=" + args.version, "build", cwd=src)
    run("/usr/bin/ditto", derived / "Build/Products/Release/Squirky.app", app)
    binary = app / "Contents/MacOS/Squirky"
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(info.get("CFBundleIdentifier") == "org.squirky.app" and
            info.get("CFBundleShortVersionString") == args.version and
            info.get("CFBundleVersion") == str(args.build), "Unexpected app identity or version")
    require(set(read("/usr/bin/lipo", "-archs", binary).split()) == {"arm64", "x86_64"},
            "Expected a universal app")
    run("xcrun", "strip", "-S", "-x", binary)
    data = binary.read_bytes()
    require(all(marker not in data for marker in (os.fsencode(Path.home()), os.fsencode(work))),
            "Local build paths found in executable")
    require(plistlib.loads((src / "Squirky/Squirky.entitlements").read_bytes()) == {},
            "Review new entitlements before distribution")
    embedded = Path("Contents/Resources/SquirkyAudio.pkg")
    if args.with_audio:
        pkg = build_audio(args, work, src, work / "companion", signer, installer)
        if args.submit:
            notarize(pkg, work, args.profile)
            validate_ticket(pkg, args.team)
        shutil.copyfile(pkg, app / embedded)
        info["SquirkyAudioPackageSHA256"] = digest(pkg)
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    flags = ["--timestamp"] if args.submit else []
    run("/usr/bin/codesign", "--force", "--options", "runtime", *flags, "--sign", signer, app)
    run("/usr/bin/codesign", "--verify", "--strict", "--deep", app)
    if args.submit:
        check_signature(app, args.team)
        notarize(app, work, args.profile)
        validate_ticket(app, args.team)
    (stage / "Applications").symlink_to("/Applications")
    (stage / "Licenses").mkdir()
    for name in LICENSES:
        shutil.copy2(src / name, stage / "Licenses")
    manifest = json.loads((src / "SOURCE-MANIFEST.json").read_text())
    require(manifest["commit"] == commit and all(digest(src / name) == value
            for name, value in manifest["files_sha256"].items()), "Source snapshot changed")
    source_zip = stage / "Squirky-Corresponding-Source.zip"
    run("git", "archive", "--format=zip", "--prefix=Squirky/", "--output", source_zip, commit, "--", *SOURCES)
    (stage / "Install.txt").write_text(
        "Drag Squirky to Applications, then open it from Applications.\n"
        "Choose apps to control for window management on macOS 27.3+. Screen Recording is separate for captures.\n"
        + ("For HDMI speaker volume on Apple silicon, open Audio and display controls > Install Squirky Audio. "
           "Installation needs administrator approval and briefly restarts audio. Brightness needs no driver.\n"
           if args.with_audio else "This download does not include an audio driver.\n")
        + "Source revision " + commit + "\n")
    dmg = work / (label + ".dmg")
    run("hdiutil", "create", "-volname", "Squirky", "-srcfolder", stage, "-format", "UDZO", dmg)
    if args.submit:
        run("/usr/bin/codesign", "--timestamp", "--sign", signer, dmg)
        notarize(dmg, work, args.profile)
        run("xcrun", "stapler", "validate", dmg)
        run("/usr/bin/codesign", "--verify", "--strict", dmg)
        run("/usr/sbin/spctl", "--assess", "--type", "open", "--context", "context:primary-signature", dmg)
    mount = work / "mounted"
    mount.mkdir()
    run("hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", mount, dmg)
    try:
        shipped = mount / app.name
        require(os.readlink(mount / "Applications") == "/Applications" and
                hashes(shipped) == hashes(app) and digest(mount / source_zip.name) == digest(source_zip),
                "Disk image payload mismatch")
        run("/usr/bin/codesign", "--verify", "--deep", "--strict", shipped)
        if args.with_audio:
            require(digest(shipped / embedded) == info["SquirkyAudioPackageSHA256"], "Modified audio installer")
            if args.submit:
                validate_ticket(shipped / embedded, args.team)
        if args.submit:
            validate_ticket(shipped, args.team)
    finally:
        run("hdiutil", "detach", mount)
    if not args.submit:
        print("Universal DMG rehearsal passed. Temporary ad hoc image discarded. No submission.")
        return
    args.output.mkdir(parents=True, exist_ok=True)
    dest = args.output / dmg.name
    with dmg.open("rb") as original, dest.open("xb") as output:
        shutil.copyfileobj(original, output)
    expected = digest(dmg)
    require(digest(dest) == expected, "Copy failed hash verification")
    with dest.with_suffix(".dmg.sha256").open("x") as out:
        out.write(f"{expected}  {dmg.name}\n")
    print("Verified local notarized DMG", dest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True, type=int)
    parser.add_argument("--previous-build", required=True, type=int)
    parser.add_argument("--team", help="Apple Developer team ID")
    parser.add_argument("--profile", help="notarytool Keychain profile name")
    parser.add_argument("--with-audio", action="store_true")
    parser.add_argument("--dmg", action="store_true", help="Universal disk image with optional Apple silicon audio installer")
    parser.add_argument("--app-only", action="store_true", help="Explicitly omit the audio installer from a DMG")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--dry-run", action="store_true", help="Verify source and release inputs offline")
    mode.add_argument("--submit", action="store_true", help="Build, sign and submit products to Apple")
    mode.add_argument("--rehearse-dmg", action="store_true", help="Exercise temporary universal DMG without Apple credentials")
    args = parser.parse_args()
    args.dmg = args.dmg or args.rehearse_dmg
    require(not args.app_only or (args.dmg and not args.with_audio), "--app-only requires a DMG without --with-audio")
    if args.dmg:
        args.with_audio = not args.app_only
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version), "Use a numeric X.Y.Z version.")
    require(999999999 >= args.build > args.previous_build >= 0, "Build must increase from the last release and fit in 9 digits.")
    if args.submit:
        require(re.fullmatch("[A-Z0-9]{10}", args.team or "") and args.profile, "Supply --team and --profile.")
    label = f"Squirky-{args.version}-{args.build}" + ("-audio" if args.with_audio and not args.dmg else "")
    if args.dmg:
        label += "-mac"
    extensions = (".dmg", ".dmg.sha256") if args.dmg else (".zip", ".zip.sha256")
    require(not any(os.path.lexists(args.output / (label + ext)) for ext in extensions),
            "Refusing to overwrite an existing release.")
    with tempfile.TemporaryDirectory(prefix="squirky-release-") as directory:
        work = Path(directory)
        src = work / "source"
        commit = snapshot(src)
        if args.dry_run:
            print(f"Offline source preflight passed for {commit} {label}. No build, signature, or upload performed.")
            return
        if args.dmg:
            public_dmg(args, work, src, label, commit)
        else:
            package(args, work, src, work / label, commit)


if __name__ == "__main__":
    main()
