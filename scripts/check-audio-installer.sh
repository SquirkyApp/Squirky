#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation
let url = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("sample.pkg")
let digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
precondition(!AudioInstaller.matches(url, expected: digest))
try Data("abc".utf8).write(to: url)
precondition(AudioInstaller.matches(url, expected: digest))
precondition(!AudioInstaller.matches(url, expected: nil))
let link = url.appendingPathExtension("link")
try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
precondition(!AudioInstaller.matches(link, expected: digest))
try Data("changed".utf8).write(to: url)
precondition(!AudioInstaller.matches(url, expected: digest))
print("Passed embedded package integrity, missing, linked and changed files")
SWIFT
swiftc Squirky/AudioInstaller.swift "$work/main.swift" -o "$work/test"
"$work/test" "$work"
