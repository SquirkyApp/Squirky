#!/bin/bash
# This isolated source fixture never signs, builds, publishes or submits anything.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
bash -n "$repo/scripts/package-team-release.sh"
python3 - "$repo" <<'PY'
from pathlib import Path
import subprocess as sp
import runpy
from unittest.mock import patch
import tempfile
import sys

root = Path(sys.argv[1])
with tempfile.TemporaryDirectory(prefix="squirky-release-test-") as work:
    checkout = Path(work) / "checkout"
    checkout.mkdir()
    def git(*params):
        sp.run(["git", "-c", "core.hooksPath=/dev/null", "-c", "user.name=Fixture",
                "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false",
                *params], cwd=checkout, check=True, stdout=sp.DEVNULL)
    git("init", "-q")
    for name in ("Squirky/MacshotCore/Macshot-GPL-3.0.txt","AudioDriver/UNLICENSE",
                 "AudioDriver/THIRD-PARTY-NOTICES.md","scripts/verify-team.sh",
                 "scripts/manage-team-install.sh","docs/project/TEAM-INSTALL.md",
                 "docs/project/TEAM-MAINTENANCE.md","docs/project/TEAM-PILOT.md","docs/project/WORKSPACES.md","docs/project/ACTIONS.md","docs/project/STREAM-DECK-PLUGIN.md","stream-deck/plugin.js","Squirky.xcodeproj/project.pbxproj",
                 "LICENSE","NOTICE","Tests/example.swift","browser-extension/manifest.json",
                 "Squirky-Bridging-Header.h","README.md","SECURITY.md","CONTRIBUTING.md","CODE_OF_CONDUCT.md"):
        path = checkout / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("offline fixture")
    script = checkout / "scripts/release-team.py"
    script.write_bytes((root / "scripts/release-team.py").read_bytes())
    # Exercise Apple's decision boundary offline. No tool or credential lookup.
    release = runpy.run_path(str(script))
    def reject(function, *args):
        try:
            function(*args)
        except SystemExit:
            return
        raise AssertionError("Unexpectedly accepted a rejected submission or identity")
    team = "A123456789"
    with patch.object(sp, "check_output", return_value='1) A "Developer ID Application: Org (A123456789)"'):
        assert release["identity"]("Application", team).endswith("(" + team + ")")
        reject(release["identity"], "Installer", team)
        reject(release["identity"], "Application", "Z123456789")
    with patch.object(sp, "run") as calls:
        with patch.object(sp, "check_output", return_value='{"id":"fixture","status":"Invalid"}'):
            reject(release["notarize"], script, checkout, "fixture")
            calls.assert_not_called()
        with patch.object(sp, "check_output", return_value='{"id":"fixture","status":"Accepted"}'):
            assert release["notarize"](script, checkout, "fixture") == "fixture"
            calls.assert_called_once_with(("xcrun", "stapler", "staple", script), check=True, cwd=checkout.resolve())
    def save():
        git("add", "-f", ".")
        git("commit", "-qm", "Fixture")
    save()
    output = Path(work) / "out"
    def check(*options, reject=None):
        test = sp.run([sys.executable, script, output, "--version", "1.0.0", "--build", "27",
                       "--previous-build", "26", *options], capture_output=True, text=True)
        if reject is None:
            assert test.returncode == 0 and "Offline source preflight passed" in test.stdout, test
        else:
            assert test.returncode and reject in test.stderr, test
    check("--dry-run")
    check("--dry-run", "--with-audio")
    check("--dry-run", "--dmg")
    check("--submit", "--dmg", reject="Supply --team")
    check("--dry-run", "--dmg", "--with-audio")
    check("--dry-run", "--dmg", "--app-only")
    check("--dry-run", "--dmg", "--app-only", "--with-audio", reject="--app-only requires")
    check("--dry-run", "--previous-build", "27", reject="must increase")
    check("--dry-run", "--version", "../1.2", reject="numeric")
    check("--dry-run", "--build", "1000000000", reject="fit in 9 digits")
    check("--submit", reject="Supply --team")
    assert not output.exists()
    output.mkdir()
    (output / "Squirky-1.0.0-27-mac.dmg.sha256").touch()
    check("--dry-run", "--dmg", reject="Refusing to overwrite")
    (output / "Squirky-1.0.0-27.zip").touch()
    check("--dry-run", reject="Refusing to overwrite")
    (checkout / "NOTICE").write_text("changed")
    check("--dry-run", "--with-audio", reject="clean checkout")
    key = checkout / "scripts/unintended.p12"
    key.touch()
    save()
    check("--dry-run", "--with-audio", reject="Rejected source entry")
    key.unlink()
    (checkout / "LICENSE").unlink()
    save()
    check("--dry-run", "--with-audio", reject="Missing required release file")
    print("PASS: isolated release snapshots, optional driver, version, signer, overwrite, privacy and license gates")
PY
