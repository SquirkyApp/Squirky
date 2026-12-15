#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d -t squirky-rename-test)"
trap '/usr/bin/find "$work" -depth -delete' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/BatchRename.swift" "$repo/Tests/BatchRenameChecks.swift" -o "$work/test"
"$work/test"
