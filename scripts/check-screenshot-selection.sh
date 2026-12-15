#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-screenshot-selection.XXXXXX)"
trap 'rm -rf "$work"' EXIT
python3 - "$repo" "$work/Selection.swift" <<'PY'
from pathlib import Path
import sys
source = (Path(sys.argv[1])/'Squirky/Screenshots.swift').read_text()
start = source.index('struct DeskDisplaySnapshot')
end = source.index('private struct DeskScreenshotHub:')
# Expose file-private selector in this temporary test translation unit only.
selection = source[start:end].replace('private final class DeskScreenshotSelectionView', 'final class DeskScreenshotSelectionView').replace('private final class DeskScreenshotSelectionWindow', 'final class DeskScreenshotSelectionWindow')
Path(sys.argv[2]).write_text('import AppKit\nimport ScreenCaptureKit\n'+selection)
PY
xcrun swiftc -target "$(uname -m)-apple-macos12.0" "$work/Selection.swift" "$repo/Tests/ScreenshotSelectionChecks.swift" -o "$work/test"
"$work/test"
