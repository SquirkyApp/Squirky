import Foundation

let presets = DeskWorkspacePreset.allCases.map(\.rawValue)
func route(_ raw: String) -> String? { DeskActionRoute.resolve(raw, presets: presets) }
for preset in presets {
    let id = "workspace-" + preset
    precondition(route("deskzones://workspace/" + preset) == id)
    precondition(route("squirky://workspace/" + preset) == id)
    precondition(route("squirky://action/" + id) == id)
}
for (alias, id) in DeskActionRoute.aliases {
    precondition(route("deskzones://" + alias) == id)
    precondition(route("squirky://" + alias) == id)
}
for denied in ["display", "record", "stop-recording", "workspace-", "workspace-ai-dev?apply=1",
               "projects/launch", "library#open", "%72egion", "../region", "region/", "paste", "clipboard"] {
    precondition(route("deskzones://action/" + denied) == nil)
    precondition(route("squirky://action/" + denied) == nil)
}
precondition(route("https://action/next-ai") == nil)
precondition(route("squirky://user@action/next-ai") == nil)
precondition(route("squirky://action/next-ai") == "next-ai")
let laptop = DeskSetup(ids: [], builtIn: true)!
let office = DeskSetup(ids: ["usb", "hdmi"], builtIn: true)!
let closed = DeskSetup(ids: ["hdmi", "usb"], builtIn: false)!
precondition(office != closed && office == DeskSetup(ids: ["hdmi", "usb"], builtIn: true))
precondition(DeskSetup(ids: [], builtIn: false) == nil && DeskSetup(ids: ["a", "a"], builtIn: true) == nil)
var trigger = DeskPreviewTrigger()
let rule = DeskPreviewRule(id: UUID(), name: "Office", setup: office, preset: "ai-dev", enabled: true)
let rules = [rule]
trigger.observe(office, rules: rules, paused: false)
precondition(trigger.pending == nil, "No focus theft on startup")
for _ in 0..<100 {
    trigger.observe(laptop, rules: rules, paused: false)
    trigger.observe(office, rules: rules, paused: false)
    trigger.observe(office, rules: rules, paused: false)
    precondition(trigger.consume(live: office, rules: rules, paused: false) == "workspace-ai-dev")
    trigger.observe(office, rules: rules, paused: false)
    precondition(trigger.consume(live: office, rules: rules, paused: false) == nil)
}
for invalid in [nil, closed, laptop] {
    trigger.observe(laptop, rules: rules, paused: false)
    trigger.observe(office, rules: rules, paused: false)
    precondition(trigger.consume(live: invalid, rules: rules, paused: false) == nil)
}
trigger.observe(laptop, rules: rules, paused: false)
trigger.observe(office, rules: rules, paused: true)
trigger.observe(office, rules: rules, paused: false)
precondition(trigger.pending == nil)
for changed in [[], [rule, rule]] {
    trigger.observe(laptop, rules: rules, paused: false)
    trigger.observe(office, rules: rules, paused: false)
    precondition(trigger.consume(live: office, rules: changed, paused: false) == nil)
}
print("PASS: old links, action restrictions, exact setup, startup, pause, recheck, duplicate and removed rules")
