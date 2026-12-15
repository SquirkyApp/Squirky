import AppKit
import Foundation

@main
struct ScreenshotDocumentChecks {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Squirky-document-check-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let library = DeskScreenshotLibrary(root: root)
        try check(try library.entries().isEmpty)
        let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 48, pixelsHigh: 32,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0..<32 { for x in 0..<48 {
            let offset = y * pixels.bytesPerRow + x * 4
            pixels.bitmapData![offset] = x < 24 ? 255 : 0
            pixels.bitmapData![offset + 1] = 0
            pixels.bitmapData![offset + 2] = x < 24 ? 0 : 255
            pixels.bitmapData![offset + 3] = 255
        } }
        let image = NSImage(size: NSSize(width: 24, height: 16))
        image.addRepresentation(pixels)
        let text = Annotation(tool: .text, startPoint: NSPoint(x: 3, y: 4), endPoint: NSPoint(x: 17, y: 18), color: .systemRed, strokeWidth: 3)
        text.text = "Editable note"
        let rect = Annotation(tool: .filledRectangle, startPoint: NSPoint(x: 21, y: 5), endPoint: NSPoint(x: 32, y: 15), color: .black, strokeWidth: 2)
        let comment = DeskScreenshotComment(x: 8, y: 12, text: "Please move this", resolved: true)
        let doc = DeskScreenshotDocument(title: "Samsung capture", image: image, annotations: [text, rect], comments: [comment])
        precondition(doc.image.size == NSSize(width: 48, height: 32), "Pixel-space normalization")
        try check(try !library.saveNewCapture(doc, clipboardOnly: true))
        precondition(!FileManager.default.fileExists(atPath: root.path), "Clipboard-only must not create any library files")
        try library.save(doc) // Explicit save remains available.
        let loaded = try library.load(id: doc.id)
        precondition(loaded.id == doc.id && loaded.title == doc.title)
        precondition(loaded.image.size == NSSize(width: 48, height: 32))
        let cg = loaded.image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        precondition(cg.width == 48 && cg.height == 32, "Retina original pixels preserved")
        let restoredPixels = NSBitmapImageRep(cgImage: cg)
        precondition(restoredPixels.colorAt(x: 4, y: 6)!.usingColorSpace(.sRGB)!.redComponent > 0.5)
        precondition(restoredPixels.colorAt(x: 40, y: 6)!.usingColorSpace(.sRGB)!.blueComponent > 0.5)
        precondition(loaded.annotations.count == 2 && loaded.annotations[0].text == "Editable note")
        precondition(loaded.annotations[1].tool == .filledRectangle, "Redaction must remain editable")
        precondition(loaded.annotations[0].startPoint == NSPoint(x: 3, y: 4))
        precondition(loaded.comments.count == 1 && loaded.comments[0].id == comment.id)
        precondition(loaded.comments[0].resolved && loaded.comments[0].text == comment.text)
        let entries = try library.entries()
        precondition(entries.count == 1 && entries[0].id == doc.id)
        doc.title = "Second revision"
        doc.comments[0].text = "Updated comment"
        try library.save(doc)
        try check(try library.load(id: doc.id).title == "Second revision")
        let folder = root.appendingPathComponent(doc.id.uuidString)
        let pointer = folder.appendingPathComponent("current")
        let savedPointer = try Data(contentsOf: pointer)
        // A failed commit must leave the prior complete revision intact.
        try FileManager.default.removeItem(at: pointer)
        try FileManager.default.createDirectory(at: pointer, withIntermediateDirectories: false)
        doc.title = "Must not commit"
        expectThrow { try library.save(doc) }
        try FileManager.default.removeItem(at: pointer)
        try savedPointer.write(to: pointer)
        try check(try library.load(id: doc.id).title == "Second revision", "Failed write preserved previous capture")
        let revision = folder.appendingPathComponent("revisions").appendingPathComponent(String(data: savedPointer, encoding: .utf8)!)
        // Strict decoding must refuse a damaged redaction instead of quietly dropping it.
        let sidecar = revision.appendingPathComponent("annotations.json")
        let originalSidecar = try Data(contentsOf: sidecar)
        try Data("[{\"tool\":999}]".utf8).write(to: sidecar)
        expectThrow { _ = try library.load(id: doc.id) }
        try originalSidecar.write(to: sidecar)
        var invalidComment = comment
        invalidComment.x = .infinity
        doc.comments = [invalidComment]
        expectThrow { try library.save(doc) }
        try check(try library.load(id: doc.id).comments[0].text == "Updated comment")
        // Never follow a pointer outside this document's revision directory.
        try Data("../../outside".utf8).write(to: pointer)
        expectThrow { _ = try library.load(id: doc.id) }
        try savedPointer.write(to: pointer)
        let originalPNG = revision.appendingPathComponent("original.png")
        let savedPNG = try Data(contentsOf: originalPNG)
        try FileManager.default.removeItem(at: originalPNG)
        let external = root.appendingPathComponent("external.png")
        try savedPNG.write(to: external)
        try FileManager.default.createSymbolicLink(at: originalPNG, withDestinationURL: external)
        expectThrow { _ = try library.load(id: doc.id) }
        try FileManager.default.removeItem(at: originalPNG)
        try savedPNG.write(to: originalPNG)
        // Unsupported documents remain untouched, with a clear version error.
        let metadataURL = revision.appendingPathComponent("metadata.json")
        let metadataData = try Data(contentsOf: metadataURL)
        var metadata = try JSONSerialization.jsonObject(with: metadataData) as! [String: Any]
        metadata["version"] = 99
        try JSONSerialization.data(withJSONObject: metadata).write(to: metadataURL)
        do { _ = try library.load(id: doc.id); preconditionFailure("Expected version rejection") }
        catch DeskScreenshotStorageError.unsupportedVersion { }
        try check(try Data(contentsOf: metadataURL) != metadataData)
        // Isolate removal in a temporary folder without touching the system Trash.
        let active = DeskScreenshotDocument(image: image)
        let expired = DeskScreenshotDocument(image: image)
        let unexpected = DeskScreenshotDocument(image: image)
        let unsafe = DeskScreenshotDocument(image: image)
        for capture in [active, expired, unexpected, unsafe] {
            try check(try library.saveNewCapture(capture, clipboardOnly: false))
        }
        try library.save(expired)
        library.setOpen(active.id, true)
        let extra = root.appendingPathComponent(unexpected.id.uuidString).appendingPathComponent("unrelated")
        try Data("keep".utf8).write(to: extra)
        let unsafeFolder = root.appendingPathComponent(unsafe.id.uuidString)
        let unsafeRevision = try String(contentsOf: unsafeFolder.appendingPathComponent("current"), encoding: .utf8)
        let link = unsafeFolder.appendingPathComponent("revisions/\(unsafeRevision)/original.png")
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: external)
        let trash = root.appendingPathComponent("test-trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
        func move(_ source: URL) throws {
            try FileManager.default.moveItem(at: source, to: trash.appendingPathComponent(source.lastPathComponent))
        }
        let future = Date().addingTimeInterval(8 * 86400)
        try check(try library.prune(.forever, now: future, trash: move) == 0)
        try check(try library.prune(.month, now: future, trash: move) == 0)
        try check(try library.prune(.day, now: future, shouldContinue: { false }, trash: move) == 0)
        try check(try library.prune(.week, now: future, trash: move) == 1)
        let moved = trash.appendingPathComponent(expired.id.uuidString)
        try check(try FileManager.default.contentsOfDirectory(atPath: moved.appendingPathComponent("revisions").path).count == 2)
        try check(try library.load(id: active.id).id == active.id)
        library.setOpen(active.id, false)
        try check(try library.prune(.day, now: future, trash: move) == 1)
        try check(try library.prune(.day, now: future, trash: move) == 0)
        try check(try Data(contentsOf: extra) == Data("keep".utf8))
        try check(try Data(contentsOf: external) == savedPNG)
        precondition(FileManager.default.fileExists(atPath: link.path))
        precondition(FileManager.default.fileExists(atPath: metadataURL.path))
        print("PASS Clipboard-only, explicit save, 1/7/30-day and forever retention, open editor protection, cancellation, unknown files, symlinks and future versions")
        print("PASS Screenshot document: original pixels, editable annotation/comment roundtrip, atomic failure, corruption, version and path rejection")
    }

    static func check(_ condition: @autoclosure () throws -> Bool, _ message: String = "Check failed") rethrows {
        let result = try condition()
        precondition(result, message)
    }

    static func expectThrow(_ body: () throws -> Void) {
        do { try body(); preconditionFailure("Expected safe rejection") } catch { }
    }
}
