#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-screen-utilities.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/ScreenUtilities.swift" "$repo/Tests/ScreenUtilitiesChecks.swift" "$repo/Squirky/WindowAccess.swift" -o "$work/check"
"$work/check"
