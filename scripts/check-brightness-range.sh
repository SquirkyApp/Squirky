#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-brightness-range.XXXXXX)"
trap 'rm -rf "$work"' EXIT
python3 - "$repo" "$work/main.swift" <<'PY'
from pathlib import Path
import sys
repo = Path(sys.argv[1])
source = (repo/'Squirky/MonitorBrightness.swift').read_text()
start = source.index('enum DeskBrightnessRange {')
end = source.index('\nenum DeskBrightnessTargetRules', start)
Path(sys.argv[2]).write_text(source[start:end]+'\n'+(repo/'Tests/BrightnessRange.swift').read_text())
PY
xcrun swiftc "$work/main.swift" -o "$work/test"
"$work/test"
