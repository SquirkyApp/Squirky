#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-display-spaces.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/DisplaySpaceRules.swift" "$repo/Tests/DisplaySpaceChecks.swift" -o "$work/test"
"$work/test"
