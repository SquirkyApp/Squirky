#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-dock-badges.XXXXXX)"
trap 'rm -rf "$work"' EXIT
cp "$repo/Tests/DockBadgeChecks.swift" "$work/main.swift"
xcrun swiftc "$repo/Squirky/DockBadgeReader.swift" "$work/main.swift" "$repo/Squirky/WindowAccess.swift" -o "$work/check"
"$work/check"
