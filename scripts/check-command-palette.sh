#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-command-palette.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/CommandPalette.swift" "$repo/Tests/CommandPaletteChecks.swift" -o "$work/test"
"$work/test"
