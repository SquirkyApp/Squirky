#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-color.XXXXXX)"
trap 'rm -rf "$work"' EXIT
{ echo 'import AppKit'; cat "$repo/Squirky/Screen.swift"; } > "$work/Screen.swift"
xcrun swiftc "$work/Screen.swift" "$repo/Squirky/ScreenColor.swift" "$repo/Tests/ScreenColorChecks.swift" -o "$work/check"
"$work/check"
