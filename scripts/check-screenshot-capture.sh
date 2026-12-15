#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-screenshot-capture.XXXXXX)"
trap 'rm -rf "$work"' EXIT
python3 - "$repo" "$work/Capture.swift" <<'PY'
from pathlib import Path
import sys
source = (Path(sys.argv[1])/'Squirky/Screenshots.swift').read_text()
start = source.index('struct DeskDisplaySnapshot')
end = source.index('private final class DeskScreenshotSelectionWindow')
Path(sys.argv[2]).write_text('import AppKit\nimport ScreenCaptureKit\n'+source[start:end])
PY
xcrun swiftc -target "$(uname -m)-apple-macos12.0" "$work/Capture.swift" "$repo/Tests/ScreenshotCaptureChecks.swift" -o "$work/test"
"$work/test"
