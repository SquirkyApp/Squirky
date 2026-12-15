#!/bin/bash
# Prepare an internal preview. Never installs software or changes audio routing.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
app="${SQUIRKY_APP:-/Applications/Squirky.app}"
driver="${SQUIRKY_DRIVER:-/Library/Audio/Plug-Ins/HAL/SquirkyAudio.driver}"
app_only=0
explicit_driver=0
usage() { echo 'Usage: package-team-release.sh [--app APP_PATH] [--app-only | --driver DRIVER_PATH] OUTPUT_DIRECTORY [RELEASE_LABEL]'; }
args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --app-only) app_only=1; shift ;;
    --app|--driver)
      [[ $# -ge 2 ]] || { usage >&2; exit 1; }
      if [[ "$1" == --app ]]; then app="$2"; else driver="$2"; explicit_driver=1; fi
      shift 2 ;;
    --help|-h) usage; exit 0 ;;
    --*) usage >&2; exit 1 ;;
    *) args+=("$1"); shift ;;
  esac
done
[[ "$app_only" == 0 || "$explicit_driver" == 0 ]] || { usage >&2; exit 1; }
[[ ${#args[@]} -ge 1 && ${#args[@]} -le 2 ]] || { usage >&2; exit 1; }
out="${args[0]}"
label="${args[1]:-Squirky-Team-Preview-$(date +%Y%m%d)}"
[[ "$label" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && "$label" != source ]] || { echo 'Release label must contain only letters, numbers, dots, underscores or hyphens.' >&2; exit 1; }
[[ -d "$app" ]] || { echo "App not found: $app" >&2; exit 1; }
[[ "$app_only" == 1 || -d "$driver" ]] || { echo "Driver not found: $driver" >&2; exit 1; }
[[ -f "$repo/docs/project/TEAM-INSTALL.md" ]] || { echo 'Team install guide missing.' >&2; exit 1; }
/usr/bin/codesign --verify --deep --strict "$app"
if [[ "$app_only" == 0 ]]; then /usr/bin/codesign --verify --strict "$driver"; fi
mkdir -p "$out"
out="$(cd "$out" && pwd)"
[[ ! -e "$out/$label.zip" && ! -e "$out/$label.zip.sha256" ]] || { echo 'Refusing to overwrite an existing release.' >&2; exit 1; }
stage="$(mktemp -d -t squirky-team-release)"
trap 'rm -rf "$stage"' EXIT
release="$stage/$label"
mkdir -p "$release/Licenses" "$stage/source"
/usr/bin/ditto "$app" "$release/Squirky.app"
cp "$repo/docs/project/TEAM-INSTALL.md" "$release/START-HERE.md"
for guide in TEAM-INSTALL.md TEAM-MAINTENANCE.md TEAM-PILOT.md WORKSPACES.md ACTIONS.md STREAM-DECK-PLUGIN.md; do
  cp "$repo/docs/project/$guide" "$release/"
done
cp "$repo/LICENSE" "$repo/NOTICE" "$release/Licenses/"
cp "$repo/Squirky/MacshotCore/Macshot-GPL-3.0.txt" "$release/Licenses/"
cp "$repo/AudioDriver/UNLICENSE" "$release/Licenses/AudioDriver-UNLICENSE"
cp "$repo/AudioDriver/THIRD-PARTY-NOTICES.md" "$release/Licenses/AudioDriver-NOTICES.md"
if [[ "$app_only" == 0 ]]; then
  mkdir -p "$release/Optional audio driver"
  bash "$repo/scripts/package-audio-driver.sh" "$driver" "$release/Optional audio driver/SquirkyAudio.pkg"
fi
# Export build sources without Git metadata, personal project history, screenshots,
# preferences, captured images, credentials, signing keys or the developer's caches.
python3 - "$repo" "$stage" "$release" "$app" "$driver" "$app_only" <<'PY'
import hashlib, json, os, pathlib, shutil, subprocess, sys
repo, stage, release, app, driver = map(pathlib.Path, sys.argv[1:6])
app_only = sys.argv[6] == "1"
roots = ['Squirky', 'AudioDriver', 'Tests', 'scripts', 'browser-extension', 'stream-deck',
         'Squirky.xcodeproj', 'Squirky-Bridging-Header.h', 'LICENSE', 'NOTICE',
         'README.md', 'SECURITY.md', 'CONTRIBUTING.md', 'CODE_OF_CONDUCT.md']
def git(*args):
    return subprocess.check_output(['git', '-C', str(repo), *args])
tracked = [pathlib.Path(os.fsdecode(p)) for p in git('ls-files', '-z').split(b'\0') if p]
def included(p):
    return p.parts[0] in roots and not any(x in ('xcuserdata', '.DS_Store') for x in p.parts)
paths = [p for p in tracked if included(p)]
archive = stage/'source-base.tar'
existing_roots = [r for r in roots if git('ls-tree', '--name-only', 'HEAD', '--', r).strip()]
subprocess.run(['git', '-C', str(repo), 'archive', '--format=tar', '--output='+str(archive), 'HEAD', '--', *existing_roots], check=True)
subprocess.run(['/usr/bin/tar', '-xf', str(archive), '-C', str(stage/'source')], check=True)
# Overlay tracked modifications and staged additions, including deletions.
head_paths = [pathlib.Path(os.fsdecode(p)) for p in git('ls-tree', '-rz', '--name-only', 'HEAD').split(b'\0') if p]
for p in head_paths:
    if not included(p): continue
    target = stage/'source'/p
    if not (repo/p).exists() and target.is_file(): target.unlink()
for p in paths:
    source, target = repo/p, stage/'source'/p
    if not source.exists(): continue
    if source.is_symlink(): raise SystemExit('Refusing source symlink: '+str(p))
    if source.is_file():
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
# Include the team guides without exporting private project records.
for p in ['scripts/package-team-release.sh', 'docs/project/TEAM-INSTALL.md',
          'docs/project/TEAM-MAINTENANCE.md', 'docs/project/TEAM-PILOT.md', 'docs/project/WORKSPACES.md']:
    target = stage/'source'/p
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(repo/p, target)
untracked = [os.fsdecode(p) for p in git('ls-files', '--others', '--exclude-standard', '-z').split(b'\0') if p and included(pathlib.Path(os.fsdecode(p))) and os.fsdecode(p) != 'scripts/package-team-release.sh']
if untracked: raise SystemExit('Stage new source files before packaging; omitted source would be ambiguous: '+', '.join(untracked))
patch = git('diff', '--binary', 'HEAD', '--', *roots)
(stage/'source'/'LOCAL-CHANGES.patch').write_bytes(patch)
commit = git('rev-parse', 'HEAD').decode().strip()
files = {}
for path in sorted((stage/'source').rglob('*')):
    if path.is_file(): files[str(path.relative_to(stage/'source'))] = hashlib.sha256(path.read_bytes()).hexdigest()
(stage/'source'/'SOURCE-MANIFEST.json').write_text(json.dumps({'base_commit':commit, 'tracked_worktree_overlay':bool(patch), 'files_sha256':files}, indent=2)+'\n')
def capture(args):
    result = subprocess.run(args, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return {'exit_code':result.returncode, 'output':result.stdout.strip()}
app_info = app/'Contents'/'Info.plist'
import plistlib
with app_info.open('rb') as f: info = plistlib.load(f)
manifest = {'distribution':'INTERNAL PREVIEW - NOT A NOTARIZED RELEASE', 'source_base_commit':commit,
 'source_contains_worktree_overlay':bool(patch), 'binary_rebuild_equivalence':'Not automatically established; release owner must use binaries built from the included source snapshot.',
 'app_version':info.get('CFBundleShortVersionString'), 'minimum_macos_declared':info.get('LSMinimumSystemVersion'),
 'app_architectures':capture(['/usr/bin/lipo','-archs',str(app/'Contents/MacOS'/info['CFBundleExecutable'])]),
 'app_signature':capture(['/usr/bin/codesign','-dv','--verbose=2',str(app)]),
 'driver_signature':None if app_only else capture(['/usr/bin/codesign','-dv','--verbose=2',str(driver)]),
 'app_gatekeeper_assessment':capture(['/usr/sbin/spctl','--assess','--type','execute','--verbose=2',str(app)])}
(release/'RELEASE-MANIFEST.json').write_text(json.dumps(manifest, indent=2)+'\n')
PY
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$stage/source" "$release/Squirky-Corresponding-Source.zip"
# Hash every payload file, including source and installer, before the outer ZIP.
python3 - "$release" <<'PY'
import hashlib, pathlib, sys
root = pathlib.Path(sys.argv[1])
rows=[]
for p in sorted(root.rglob('*')):
    if p.is_file(): rows.append(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+str(p.relative_to(root)))
(root/'SHA256SUMS.txt').write_text('\n'.join(rows)+'\n')
PY
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$release" "$out/$label.zip"
(cd "$out" && shasum -a 256 "$label.zip" > "$label.zip.sha256")
printf 'Prepared internal preview (not installed): %s\n' "$out/$label.zip"
printf 'Review START-HERE.md and RELEASE-MANIFEST.json before sharing.\n'
