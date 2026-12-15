#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-sound-test.XXXXXX)"
trap 'rm -rf "$work"' EXIT
python3 - "$repo" "$work/Test.swift" <<'PY'
from pathlib import Path
import sys
repo=Path(sys.argv[1])
source=(repo/'Squirky/AudioControls.swift').read_text()
start=source.index('final class DeskAudioSoundTest:')
end=source.index('\nstruct DeskAudioControlsView:', start)
Path(sys.argv[2]).write_text((repo/'Tests/SoundTestLifecycle.swift').read_text()+'\n'+source[start:end])
PY
xcrun swiftc -parse-as-library "$work/Test.swift" -o "$work/test"
"$work/test"
