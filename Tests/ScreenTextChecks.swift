import AppKit
import CoreText

@main struct ScreenTextChecks {
    static func fixture(_ lines: [String]) -> CGImage {
        let context = CGContext(data: nil, width: 680, height: 200, bitsPerComponent: 8,
            bytesPerRow: 680 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 680, height: 200))
        for (index, line) in lines.enumerated() {
            let text = NSAttributedString(string: line, attributes: [
                .font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black
            ])
            context.textPosition = CGPoint(x: 34, y: 134 - 72 * index)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
        }
        return context.makeImage()!
    }

    @MainActor static func main() throws {
        let text = try DeskScreenText.recognize(fixture(["Desk Zones", "Build passed"]))
        precondition(text == "Desk Zones\nBuild passed", "Vision should retain reading order")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Previous", forType: .string)
        let original = board.changeCount
        let blank = try DeskScreenText.recognize(fixture([]))
        precondition(DeskScreenText.copy(blank, to: board, expectedChange: original) == .empty)
        precondition(board.changeCount == original && board.string(forType: .string) == "Previous")
        board.clearContents()
        board.setString("Newer copy", forType: .string)
        precondition(DeskScreenText.copy(text, to: board, expectedChange: original) == .clipboardChanged)
        precondition(board.string(forType: .string) == "Newer copy")
        precondition(DeskScreenText.copy(text, to: board, expectedChange: board.changeCount) == .copied)
        precondition(board.string(forType: .string) == text && board.availableType(from: [.png, .tiff]) == nil)
        print("Vision recognized both fixture lines in reading order. Blank selection and newer clipboard contents were preserved on a private pasteboard.")
    }
}
