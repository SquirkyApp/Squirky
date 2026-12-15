#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-zone-span.XXXXXX)"
trap 'rm -rf "$work"' EXIT
python3 - "$repo" "$work/main.swift" <<'PY'
from pathlib import Path
import sys
repo=Path(sys.argv[1])
source=(repo/'Squirky/Squirky.swift').read_text()
functions=source[source.index('private func verticalSeamDistance'):source.index('func checkSnapKeyOnWindowMoveStart')]
checks=(repo/'Tests/ZoneSpanChecks.swift').read_text()
Path(sys.argv[2]).write_text('import AppKit\n'+functions.replace('private func ', 'func ')+checks)
PY
xcrun swiftc "$repo/Squirky/ZoneSpanRules.swift" "$work/main.swift" -o "$work/check"
"$work/check"
