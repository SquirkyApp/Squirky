import AppKit

@main
struct ScreenColorChecks {
    @MainActor static func main() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let fixtures: [(NSColor, String)] = [
            (.black, "#000000"),
            (.white, "#FFFFFF"),
            (NSColor(srgbRed: 0.5, green: 0.125, blue: 1, alpha: 1), "#8020FF")
        ]
        for (color, expected) in fixtures {
            precondition(DeskScreenColor.copy(color, to: board) == expected)
            precondition(board.string(forType: .string) == expected)
        }
        for i in 0..<15 { DeskScreenColor.remember(String(format: "#%06X", i)) }
        DeskScreenColor.remember("#000009")
        precondition(DeskScreenColor.history.count == 12 && DeskScreenColor.history.first == "#000009")
        precondition(Set(DeskScreenColor.history).count == 12)
        print("PASS: native sRGB conversion, rounding, uppercase hex and pasteable text")
    }
}
