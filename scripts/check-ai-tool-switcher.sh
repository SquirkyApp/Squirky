#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-ai-tools.XXXXXX)"
trap 'rm -rf "$work"' EXIT
{ echo 'import AppKit'; cat "$repo/Squirky/Screen.swift"; } > "$work/Screen.swift"
xcrun swiftc "$work/Screen.swift" "$repo/Squirky/ScreenColor.swift" "$repo/Squirky/AIToolSwitcher.swift" "$repo/Tests/AIToolSwitcherChecks.swift" -o "$work/check"
"$work/check"
