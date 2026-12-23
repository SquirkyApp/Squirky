#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-tab-button.XXXXXX)"
trap 'rm -rf "$work"' EXIT
python3 - "$repo" "$work/Button.swift" <<'PY'
from pathlib import Path
import sys
source = (Path(sys.argv[1])/'Squirky/ZoneTabs.swift').read_text()
start = source.index('private final class DeskTabOperation')
end = source.index('private final class DeskTabPanel:',start)
Path(sys.argv[2]).write_text('import AppKit\n'+source[start:end].replace('private final class DeskTabButton:', 'final class DeskTabButton:').replace('private final class DeskStackDragHandle:', 'final class DeskStackDragHandle:'))
PY
xcrun swiftc -parse-as-library "$work/Button.swift" "$repo/Tests/ZoneTabButtonChecks.swift" "$repo/Squirky/WindowAccess.swift" -o "$work/test"
"$work/test"
