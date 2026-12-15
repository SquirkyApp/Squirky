import AppKit
import CoreText

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError(message) }
}

_ = NSApplication.shared
let width = 400, height = 240
let source = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
// Deliberately mismatched logical points and pixels, like a Retina image.
source.size = NSSize(width: 200, height: 120)
for y in 0..<height {
    for x in 0..<width {
        let pixel = source.bitmapData! + y * source.bytesPerRow + x * 4
        pixel[0] = 255; pixel[1] = 255; pixel[2] = y < height / 2 ? 255 : 0; pixel[3] = 255
    }
}
let original = NSImage(size: NSSize(width: 200, height: 120))
original.addRepresentation(source)
let document = DeskScreenshotDocument(title: "Rendering fixture", image: original)
expect(document.image.size == NSSize(width: width, height: height), "Image coordinates must be original pixels")

let clipboard = NSPasteboard.withUniqueName()
defer { clipboard.releaseGlobally() }
expect(DeskScreenshotClipboard.copyOriginal(source.cgImage!, to: clipboard), "Fresh capture must copy immediately")
let originalClipboard = clipboard.data(forType: .png)!
let copiedOriginal = NSBitmapImageRep(data: originalClipboard)!
expect(copiedOriginal.pixelsWide == width && copiedOriginal.pixelsHigh == height, "Clipboard must retain original pixels")
expect(clipboard.data(forType: .tiff) != nil && NSImage(pasteboard: clipboard) != nil, "Native paste targets must recognize the image")

let redact = Annotation(tool: .filledRectangle, startPoint: NSPoint(x: 20, y: 20),
    endPoint: NSPoint(x: 100, y: 70), color: .black, strokeWidth: 4)
document.annotations = [redact]
let png = DeskScreenshotRenderer.png(document: document, includeComments: false)!
let rendered = NSBitmapImageRep(data: png)!
expect(clipboard.data(forType: .png) == originalClipboard, "Drawing must not replace the captured clipboard image")
expect(DeskScreenshotClipboard.copyPNG(png, to: clipboard), "Explicit Copy must write annotations")
let copiedEdit = NSBitmapImageRep(data: clipboard.data(forType: .png)!)!
let copiedRedaction = copiedEdit.colorAt(x: 50, y: height - 40)!.usingColorSpace(.deviceRGB)!
expect(copiedRedaction.redComponent < 0.01, "Explicit Copy must include the redaction")
expect(rendered.pixelsWide == width && rendered.pixelsHigh == height, "Export must retain original pixels")
let redacted = rendered.colorAt(x: 50, y: height - 40)!.usingColorSpace(.deviceRGB)!
expect(redacted.redComponent < 0.01 && redacted.greenComponent < 0.01 && redacted.blueComponent < 0.01,
       "Macshot bottom-left redaction must be opaque in exported pixels")
let untouched = rendered.colorAt(x: 50, y: 40)!.usingColorSpace(.deviceRGB)!
expect(untouched.redComponent > 0.95 && untouched.greenComponent > 0.95 && untouched.blueComponent > 0.95,
       "Export must not flip the source or redact the wrong side")

document.comments = [DeskScreenshotComment(x: 300, y: 40, text: "Top-right comment")]
let withComments = NSBitmapImageRep(data: DeskScreenshotRenderer.png(document: document)!)!
let pin = withComments.colorAt(x: 305, y: 43)!.usingColorSpace(.deviceRGB)!
let without = rendered.colorAt(x: 305, y: 43)!.usingColorSpace(.deviceRGB)!
expect(abs(pin.blueComponent - without.blueComponent) > 0.1, "Top-left comment coordinates must draw on the correct side")
let opposite = withComments.colorAt(x: 305, y: height - 43)!.usingColorSpace(.deviceRGB)!
expect(opposite.redComponent > 0.95 && opposite.greenComponent > 0.95 && opposite.blueComponent < 0.05,
       "Comment pin must not appear on the opposite side")

let text = Annotation(tool: .text, startPoint: NSPoint(x: 120, y: 80),
    endPoint: NSPoint(x: 280, y: 140), color: .red, strokeWidth: 4)
text.text = "Editable text"
text.attributedText = NSAttributedString(string: text.text!, attributes: [
    .font: NSFont.systemFont(ofSize: 24), .foregroundColor: NSColor.red
])
text.textDrawRect = NSRect(x: 120, y: 80, width: 180, height: 60)
expect(text.reRenderTextImage(), "Macshot text annotation must build its image")
document.annotations.append(text)
let edited = DeskScreenshotRenderer.png(document: document)!
let root = FileManager.default.temporaryDirectory.appendingPathComponent("Squirky-editor-test-" + UUID().uuidString)
defer { try? FileManager.default.removeItem(at: root) }
let library = DeskScreenshotLibrary(root: root)
try library.save(document)
let restored = try library.load(id: document.id)
let restoredPNG = DeskScreenshotRenderer.png(document: restored)!
let before = NSBitmapImageRep(data: edited)!
let after = NSBitmapImageRep(data: restoredPNG)!
expect(before.pixelsWide == after.pixelsWide && before.pixelsHigh == after.pixelsHigh, "Restored export size must match")
expect(Data(bytes: before.bitmapData!, count: before.bytesPerRow * height) == Data(bytes: after.bitmapData!, count: after.bytesPerRow * height),
       "Saving and reopening must preserve rendered annotations, comment pins and text")
expect(restored.comments.first?.text == "Top-right comment", "Comment body must persist separately from flattened pins")

let editor = DeskScreenshotEditor(document: restored, onSave: { try library.save($0) })
editor.markSaved()
expect(editor.window != nil && editor.approveClose(), "Saved editor should initialize and close without prompting")
expect(DeskScreenshotClipboard.containsCopiedScreenshot(on: clipboard), "Copied screenshot must be tracked")
func key(_ characters: String, modifiers: NSEvent.ModifierFlags, repeatKey: Bool = false) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                    windowNumber: 0, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: repeatKey, keyCode: 9)!
}
let paste = key("v", modifiers: .command)
expect(DeskScreenshotPasteMonitor.shouldHide(event: paste, destinationPID: 2, ownPID: 1, ownsClipboard: true), "External paste should hide capture windows")
expect(!DeskScreenshotPasteMonitor.shouldHide(event: paste, destinationPID: 1, ownPID: 1, ownsClipboard: true), "Paste inside Squirky must not hide editors")
expect(!DeskScreenshotPasteMonitor.shouldHide(event: paste, destinationPID: 2, ownPID: 1, ownsClipboard: false), "Unrelated clipboard must not dismiss capture windows")
for other in [key("v", modifiers: []), key("c", modifiers: .command),
              key("v", modifiers: [.command, .shift]), key("v", modifiers: .command, repeatKey: true)] {
    expect(!DeskScreenshotPasteMonitor.shouldHide(event: other, destinationPID: 2, ownPID: 1, ownsClipboard: true), "Other shortcuts and repeats must not dismiss capture windows")
}
clipboard.clearContents()
clipboard.setString("Unrelated copied text", forType: .string)
expect(!DeskScreenshotClipboard.containsCopiedScreenshot(on: clipboard), "Replacing the clipboard must invalidate screenshot ownership")
print("PASS: external screenshot paste detection, own-app/other-key rejection and clipboard replacement")
print("PASS: original-resolution PNG, nonflipped redaction, top-left comment pins, Macshot text, editable roundtrip and editor construction")

func button(named title: String, in view: NSView) -> NSButton? {
    if let button = view as? NSButton, button.title == title { return button }
    for child in view.subviews {
        if let match = button(named: title, in: child) { return match }
    }
    return nil
}

let pinButton = button(named: "Pin Screenshot", in: editor.window!.contentView!)!
let identifier = NSUserInterfaceItemIdentifier("Squirky.Pin." + restored.id.uuidString)
func visiblePin() -> NSPanel? {
    NSApp.windows.first { $0.identifier == identifier && $0.isVisible } as? NSPanel
}
pinButton.performClick(nil)
let firstPin = visiblePin()!
expect(firstPin.level == .floating && !firstPin.hidesOnDeactivate &&
       firstPin.styleMask.contains([.closable, .resizable]), "Reference must stay floating with native close and resize")
let pinnedBitmap = ((firstPin.contentView as! NSImageView).image!.representations.first as! NSBitmapImageRep)
expect(Data(bytes: pinnedBitmap.bitmapData!, count: pinnedBitmap.bytesPerRow * height) ==
       Data(bytes: after.bitmapData!, count: after.bytesPerRow * height), "Pin must flatten the current edits and comment markers")
let originalFrame = firstPin.frame
restored.annotations.removeAll()
pinButton.performClick(nil)
expect(visiblePin() === firstPin && firstPin.frame == originalFrame, "Repinning refreshes the same panel in place")
let updatedBitmap = ((firstPin.contentView as! NSImageView).image!.representations.first as! NSBitmapImageRep)
expect(updatedBitmap.colorAt(x: 50, y: height - 40)!.usingColorSpace(.deviceRGB)!.redComponent > 0.95,
       "Repinning must refresh changed annotations")
firstPin.performClose(nil)
expect(visiblePin() == nil, "Native close dismisses the reference")
pinButton.performClick(nil)
let secondPin = visiblePin()!
expect(secondPin !== firstPin, "Closing must release pin ownership before the editor can pin again")
editor.close()
expect(secondPin.isVisible, "Closing a saved editor must preserve its pinned reference")
secondPin.performClose(nil)
print("PASS: Pin Screenshot button, flattened edits, in-place refresh, native close/resize, independent editor lifetime")

func waitForRecognition(_ copyButton: NSButton) {
    let deadline = Date().addingTimeInterval(20)
    while !copyButton.isEnabled && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    expect(copyButton.isEnabled, "Vision OCR timed out")
}

let ocrSize = NSSize(width: 680, height: 200)
let context = CGContext(data: nil, width: 680, height: 200, bitsPerComponent: 8,
    bytesPerRow: 680 * 4, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.setFillColor(CGColor(gray: 1, alpha: 1))
context.fill(CGRect(origin: .zero, size: ocrSize))
for (index, line) in ["Build passed", "Secret token"].enumerated() {
    let attributed = NSAttributedString(string: line, attributes: [
        .font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black
    ])
    context.textPosition = CGPoint(x: 34, y: 134 - 72 * index)
    CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
}
let ocrPixels = context.makeImage()!
let initialText = try DeskScreenText.recognize(ocrPixels)
expect(initialText == "Build passed\nSecret token", "Original should contain both fixture lines")
let ocrDocument = DeskScreenshotDocument(title: "Code output", image: NSImage(cgImage: ocrPixels, size: ocrSize))
ocrDocument.annotations.append(Annotation(tool: .filledRectangle, startPoint: NSPoint(x: 0, y: 0),
    endPoint: NSPoint(x: 680, y: 110), color: .black, strokeWidth: 4))
try library.save(ocrDocument)
let reopened = try library.load(id: ocrDocument.id)
let ocrEditor = DeskScreenshotEditor(document: reopened, clipboard: clipboard, onSave: { try library.save($0) })
ocrEditor.markSaved()
ocrEditor.window!.orderFront(nil)
let copyText = button(named: "Copy Text", in: ocrEditor.window!.contentView!)!
let copyImage = button(named: "Copy PNG", in: ocrEditor.window!.contentView!)!
copyText.performClick(nil)
waitForRecognition(copyText)
expect(clipboard.string(forType: .string) == "Build passed", "Editor OCR must only copy the visible unredacted text")

copyText.performClick(nil)
clipboard.clearContents()
clipboard.setString("Newer copy", forType: .string)
waitForRecognition(copyText)
expect(clipboard.string(forType: .string) == "Newer copy", "Pending editor OCR must preserve a newer clipboard item")

reopened.annotations.append(Annotation(tool: .filledRectangle, startPoint: .zero,
    endPoint: NSPoint(x: 680, y: 200), color: .black, strokeWidth: 4))
copyImage.performClick(nil)
let priorCopy = clipboard.changeCount
copyText.performClick(nil)
waitForRecognition(copyText)
expect(clipboard.changeCount == priorCopy && clipboard.data(forType: .png) != nil, "Blank OCR must preserve the image clipboard")
reopened.annotations.removeAll()
copyText.performClick(nil)
ocrEditor.close()
RunLoop.main.run(until: Date().addingTimeInterval(0.4))
expect(copyText.isEnabled && clipboard.changeCount == priorCopy, "Closed editor must cancel pending clipboard writes")
print("PASS: reopened screenshot Copy Text button, visible text only, redactions, empty image, newer clipboard and editor closure")

let unsaved = DeskScreenshotDocument(image: ocrDocument.image)
var savedCopies = 0
let privateEditor = DeskScreenshotEditor(document: unsaved, clipboard: clipboard, onSave: {
    try library.save($0)
    savedCopies += 1
})
privateEditor.markClipboardCopy()
expect(privateEditor.approveClose() && savedCopies == 0, "An unedited clipboard capture needs no save prompt")
button(named: "Save editable", in: privateEditor.window!.contentView!)!.performClick(nil)
let manuallySaved = try library.load(id: unsaved.id)
expect(savedCopies == 1 && manuallySaved.id == unsaved.id, "Explicit save must still work")
privateEditor.close()
print("PASS: clipboard-only unedited close and explicit Save editable button")
