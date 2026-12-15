#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp Tests/ActionRulesChecks.swift "$work/main.swift"
xcrun swiftc Squirky/ActionRules.swift Squirky/WorkspacePlan.swift "$work/main.swift" -o "$work/check"
"$work/check"
