#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-screenshot-editor.XXXXXX)"
trap 'rm -rf "$work"' EXIT
cp "$repo/Tests/ScreenshotEditorRendering.swift" "$work/main.swift"
xcrun swiftc "$repo"/Squirky/MacshotCore/*.swift \
  "$repo/Squirky/ScreenshotDocument.swift" "$repo/Squirky/ScreenshotEditor.swift" \
  "$repo/Squirky/ScreenshotPasteMonitor.swift" "$repo/Squirky/ScreenText.swift" \
  "$work/main.swift" -o "$work/check"
"$work/check"
