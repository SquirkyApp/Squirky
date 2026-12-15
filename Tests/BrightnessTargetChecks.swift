let rules = DeskBrightnessTargetRules.self
precondition(rules.target(external: [], pointer: 1, main: 1) == nil)
precondition(rules.target(external: [2], pointer: 1, main: 1) == 2)
precondition(rules.target(external: [3, 4], pointer: 4, main: 1) == 4)
precondition(rules.target(external: [3, 4], pointer: 1, main: 3) == 3)
precondition(rules.target(external: [3, 4], pointer: 1, main: 1) == nil)
// Explicit target takes priority regardless of brand or pointer position.
precondition(rules.target(external: [2, 3], preferred: 2, pointer: 3, main: 3) == 2)
// A disconnected preference cannot strand keys or route to a stale display ID.
precondition(rules.target(external: [3, 4], preferred: 2, pointer: 4, main: 3) == 4)
precondition(rules.target(external: [3], preferred: 2, pointer: 1, main: 1) == 3)
precondition(rules.target(external: [], preferred: 2, pointer: 1, main: 1) == nil)
print("Display targeting passed: built-in fallback, single display, pointer/main selection, explicit choice, disconnected choice, ambiguous external fallback.")

// Keyboard routing includes the built-in screen instead of forcing external fallback.
precondition(rules.keyboardTarget(displays: [1, 2], preferred: nil, pointer: 1, main: 2) == 1)
precondition(rules.keyboardTarget(displays: [1, 2], preferred: 2, pointer: 1, main: 1) == 2)
precondition(rules.keyboardTarget(displays: [1, 2], preferred: 99, pointer: 1, main: 2) == 1)
precondition(rules.keyboardTarget(displays: [1, 2], preferred: nil, pointer: 2, main: 1) == 2)
precondition(rules.keyboardTarget(displays: [1], preferred: nil, pointer: nil, main: nil) == 1)
precondition(rules.keyboardTarget(displays: [], preferred: nil, pointer: 2, main: 1) == nil)
print("Keyboard display rules passed: native pointer, external pointer, fixed display, disconnected preference, missing pointer, no displays.")
