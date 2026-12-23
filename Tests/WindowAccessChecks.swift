import AppKit
var grants = Set<String>()
var prompts = [String]()
func mockAny() -> Bool { !grants.isEmpty }
func mockTrust(_ options: CFDictionary) -> Bool {
    guard #available(macOS 27.3, *) else { return false }
    let dictionary = options as NSDictionary
    let value = dictionary[kAXTrustedCheckOptionTargetBundleIdentifier as String]
    let ids = value as? [String] ?? [value as! String]
    if dictionary[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String] as? Bool == true {
        prompts.append(contentsOf: ids)
    }
    return !ids.isEmpty && grants.isSuperset(of: ids)
}
if #available(macOS 27.3, *) {
    precondition(!WindowAccess.allows(nil) && !WindowAccess.allows("test.first"))
    grants.insert("test.first")
    precondition(WindowAccess.allows("test.first") && !WindowAccess.allows("test.second"))
    precondition(!WindowAccess.globalKeys && !WindowAccess.allows("com.apple.dock"))
    grants.removeAll()
    precondition(!WindowAccess.allows("test.first"))
    WindowAccess.request(["", kAXTrustedCheckTargetAllApplications as String, "test.absent"])
    precondition(prompts.isEmpty)
    WindowAccess.request(["test.second", "test.first", "test.absent"])
    precondition(prompts == ["test.first", "test.second"])
    grants.insert("test.first")
    prompts.removeAll()
    WindowAccess.request(["test.first", "test.second"])
    precondition(prompts == ["test.second"])
    prompts.removeAll()
    let all = kAXTrustedCheckTargetAllApplications as String
    WindowAccess.request([all])
    precondition(prompts.isEmpty)
    WindowAccess.requestSystemWideAfterConfirmation()
    precondition(prompts == [all] && !WindowAccess.globalKeys)
    grants.insert(all)
    WindowAccess.requestSystemWideAfterConfirmation()
    precondition(prompts == [all] && WindowAccess.globalKeys)
    print("Passed scoped batches, denial, revocation, Dock isolation and separate explicit system-wide request")
}
