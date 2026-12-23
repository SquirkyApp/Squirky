#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
var state = WindowAccessChanges()
let one: [Int32:String] = [10:"first"]
let pair: [Int32:String] = [10:"first",20:"second"]
precondition(!state.update(allowed: [:], systemWide: false).needsRecovery)
precondition(state.update(allowed: one, systemWide: false).added == one)
let next = state.update(allowed: pair, systemWide: false)
precondition(next.added == [20:"second"] && next.removed.isEmpty && !next.keyboardChanged)
for _ in 0..<100 { precondition(!state.update(allowed: pair, systemWide: false).needsRecovery) }
precondition(state.update(allowed: pair, systemWide: true).keyboardChanged)
let revoked = state.update(allowed: one, systemWide: false)
precondition(revoked.removed == [20] && revoked.keyboardChanged)
let reused = state.update(allowed: [10:"different"], systemWide: false)
precondition(reused.removed == [10] && reused.added == [10:"different"])
precondition(state.update(allowed: [:], systemWide: false).removed == [10])
precondition(state.update(allowed: one, systemWide: false).added == one)
print("Passed first and additional grants, stable refresh, scope changes, revocation, PID reuse and regrant")
SWIFT
swiftc Squirky/WindowAccessChanges.swift "$work/main.swift" -o "$work/check"
"$work/check"
