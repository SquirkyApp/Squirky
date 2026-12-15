import Foundation
@main struct DisplayLayoutChecks {
    static func main() throws {
        var store = DeskDisplayLayoutStore()
        let valid: Set<String> = ["two", "five", "grid"]
        store.set(display: "laptop-uuid", space: 1, layoutID: "two", perDesktop: false)
        store.set(display: "samsung-uuid", space: 1, layoutID: "five", perDesktop: false)
        precondition(store.layout(display: "laptop-uuid", space: 1, perDesktop: false, validIDs: valid) == "two")
        precondition(store.layout(display: "samsung-uuid", space: 1, perDesktop: false, validIDs: valid) == "five")
        store.set(display: "laptop-uuid", space: 2, layoutID: "grid", perDesktop: true)
        store.set(display: "laptop-uuid", space: 1, layoutID: "two", perDesktop: true)
        precondition(store.layout(display: "laptop-uuid", space: 2, perDesktop: true, validIDs: valid) == "grid")
        precondition(store.layout(display: "laptop-uuid", space: 2, perDesktop: false, validIDs: valid) == "two")
        precondition(store.layout(display: "samsung-uuid", space: 2, perDesktop: true, validIDs: valid) == "five")
        let restored = try JSONDecoder().decode(DeskDisplayLayoutStore.self, from: JSONEncoder().encode(store))
        precondition(restored.layout(display: "samsung-uuid", space: 1, perDesktop: true, validIDs: valid) == "five")
        precondition(restored.layout(display: "laptop-uuid", space: 1, perDesktop: true, validIDs: ["grid"]) == nil)
        precondition(restored.layout(display: "laptop-uuid", space: 2, perDesktop: true, validIDs: ["grid"]) == "grid")
        precondition(restored.layout(display: "unknown-uuid", space: 1, perDesktop: true, validIDs: valid) == nil)
        let reconnected = [5: "office", 8: "samsung-uuid"]
        precondition(DeskRememberedDisplay.screenNumber(uuid: "samsung-uuid", connected: reconnected) == 8)
        precondition(DeskRememberedDisplay.screenNumber(uuid: "samsung-uuid", connected: [5: "office"]) == nil)
        precondition(DeskRememberedDisplay.screenNumber(uuid: nil, connected: reconnected) == nil)
        precondition(DeskRememberedDisplay.screenNumber(uuid: "office", connected: [5: "office", 6: "OFFICE"]) == nil)
        print("Display layout checks passed: independent monitors, desktop overrides on/off, defaults, persistent IDs, JSON reload, deleted layouts and unknown displays.")
    }
}
