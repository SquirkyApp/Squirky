#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-screen-text.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -target "$(uname -m)-apple-macos12.0" -parse-as-library \
    "$repo/Squirky/ScreenText.swift" "$repo/Tests/ScreenTextChecks.swift" -o "$work/check"
"$work/check"
