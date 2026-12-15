#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d /tmp/squirky-action-bindings.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc Squirky/HotKey.swift Squirky/CommandShortcut.swift Squirky/ActionBindings.swift \
    Tests/ActionBindingChecks.swift -o "$work/check"
"$work/check"
