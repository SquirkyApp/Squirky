#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
xcrun swiftc -parse-as-library Squirky/Updater.swift Tests/UpdateChecks.swift -o "$work/check"
if [[ $# == 0 && -f site/index.html ]]; then set -- site/index.html; fi
"$work/check" "$@"
