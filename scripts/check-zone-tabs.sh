#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-zone-tabs.XXXXXX)"
trap 'rm -rf "$work"' EXIT
cp "$repo/Tests/ZoneTabChecks.swift" "$work/main.swift"
xcrun swiftc "$repo/Squirky/DisplayCoordinates.swift" "$repo/Squirky/ZoneTabRules.swift" "$work/main.swift" -o "$work/check"
"$work/check"
