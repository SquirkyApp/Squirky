import Foundation

@main struct DisplaySpaceChecks {
    static func main() {
        func display(_ id: String, _ spaces: [UInt64], current: UInt64) -> [String: Any] {
            ["Display Identifier": id, "Spaces": spaces.map { ["ManagedSpaceID": NSNumber(value: $0)] },
             "Current Space": ["ManagedSpaceID": NSNumber(value: current)]]
        }
        let records = [display("laptop", [11, 12], current: 12), display("external", [31, 32, 33], current: 31)]
        precondition(DeskDisplaySpaceRules.currentNumber(display: "laptop", activeSpaceID: 31, managedDisplays: records) == 2)
        precondition(DeskDisplaySpaceRules.currentNumber(display: "external", activeSpaceID: 12, managedDisplays: records) == 1)
        precondition(DeskDisplaySpaceRules.currentNumber(display: "external", activeSpaceID: 31, managedDisplays: records) == 1)
        precondition(DeskDisplaySpaceRules.currentNumber(display: nil, activeSpaceID: 12, managedDisplays: records) == 2)
        precondition(DeskDisplaySpaceRules.currentNumber(display: "missing", activeSpaceID: 31, managedDisplays: records) == nil)
        let shared = [display("Main", [41, 42], current: 42)]
        precondition(DeskDisplaySpaceRules.currentNumber(display: "laptop", activeSpaceID: 41, managedDisplays: shared) == 2)
        precondition(DeskDisplaySpaceRules.currentNumber(display: "external", activeSpaceID: 41, managedDisplays: shared) == 2)
        let ambiguous = shared + [display("other", [50], current: 50)]
        precondition(DeskDisplaySpaceRules.currentNumber(display: "missing", activeSpaceID: 50, managedDisplays: ambiguous) == nil)
        precondition(DeskDisplaySpaceRules.currentNumber(display: "laptop", activeSpaceID: 12,
                         managedDisplays: [display("laptop", [11, 12], current: 99)]) == nil)
        precondition(DeskDisplaySpaceRules.currentNumber(display: "laptop", activeSpaceID: 12,
                         managedDisplays: [["Display Identifier": "laptop"]]) == nil)
        precondition(DeskDisplaySpaceRules.currentNumber(display: "laptop", activeSpaceID: 12, managedDisplays: []) == nil)
        print("Display Space checks passed: independent display desktops, Dock movement, shared Main Spaces, missing/malformed display records and legacy global lookup.")
    }
}
