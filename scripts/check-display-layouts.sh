#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-display-layouts.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/DisplayLayoutStore.swift" "$repo/Tests/DisplayLayoutChecks.swift" -o "$work/test"
"$work/test"
