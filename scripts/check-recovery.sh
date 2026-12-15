#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library Squirky/RecoveryPolicy.swift Tests/RecoveryChecks.swift -o "$work/test"
"$work/test"
