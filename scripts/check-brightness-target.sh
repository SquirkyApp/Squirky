#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-target-check.XXXXXX)"
trap 'rm -rf "$work"' EXIT
python3 - "$repo" "$work/main.swift" <<'PY'
from pathlib import Path
import sys
repo=Path(sys.argv[1])
s=(repo/'Squirky/MonitorBrightness.swift').read_text()
Path(sys.argv[2]).write_text(s[s.index('enum DeskBrightnessTargetRules {'):s.index('protocol DeskBrightnessHardware:')]+(repo/'Tests/BrightnessTargetChecks.swift').read_text())
PY
xcrun swiftc "$work/main.swift" -o "$work/test"
"$work/test"
