#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-command-shortcut.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc "$repo/Squirky/HotKey.swift" "$repo/Squirky/CommandShortcut.swift" \
    "$repo/Tests/CommandShortcutChecks.swift" -o "$work/check"
"$work/check"
