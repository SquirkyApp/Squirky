#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
python_path="$(command -v python3)"
"$python_path" - "$repo" "$python_path" <<'PY'
import hashlib, base64, json, os, shlex, shutil, sys
from pathlib import Path
repo, python = Path(sys.argv[1]), sys.argv[2]
source = repo/'browser-extension'
manifest = json.loads((source/'manifest.json').read_text())
public_key = base64.b64decode(manifest['key'])
extension_id = ''.join(chr(97 + int(n, 16)) for n in hashlib.sha256(public_key).hexdigest()[:32])
assert extension_id == (source/'extension-id.txt').read_text().strip()
support = Path.home()/'Library/Application Support/Squirky/BrowserCapture'
support.mkdir(parents=True, mode=0o700, exist_ok=True)
if support.is_symlink(): raise SystemExit('Refusing a symlinked host directory')
os.chmod(support, 0o700)
extension = support/'extension'
extension.mkdir(mode=0o700, exist_ok=True)
if extension.is_symlink(): raise SystemExit('Refusing a symlinked extension directory')
for name in ['manifest.json', 'popup.html', 'popup.js', 'extension-id.txt', 'README.md']:
    destination = extension/name
    if destination.is_symlink(): raise SystemExit('Refusing a symlinked extension file')
    shutil.copy2(source/name, destination)
    destination.chmod(0o600)
shutil.copy2(source/'README.md', support/'README.md')
host = support/'native_host.py'
if host.is_symlink(): raise SystemExit('Refusing a symlinked host file')
shutil.copy2(source/'native_host.py', host)
host.chmod(0o600)
launcher = support/'squirky-capture-host'
if launcher.is_symlink(): raise SystemExit('Refusing a symlinked launcher')
launcher.write_text('#!/bin/sh\nexec '+shlex.quote(python)+' '+shlex.quote(str(host))+' "$@"\n')
launcher.chmod(0o700)
native_manifest = {'name':'org.squirky.app.capture', 'description':'Squirky local full-page capture',
                   'path':str(launcher), 'type':'stdio', 'allowed_origins':['chrome-extension://'+extension_id+'/']}
for browser in ['Google/Chrome', 'Microsoft Edge', 'BraveSoftware/Brave-Browser']:
    directory = Path.home()/'Library/Application Support'/browser/'NativeMessagingHosts'
    directory.mkdir(parents=True, exist_ok=True)
    destination = directory/'org.squirky.app.capture.json'
    destination.write_text(json.dumps(native_manifest, indent=2)+'\n')
    destination.chmod(0o600)
    print('Host registered:', destination)
print('Next: load unpacked extension folder in your Chromium browser:', extension)
print('Expected extension ID:', extension_id)
PY
