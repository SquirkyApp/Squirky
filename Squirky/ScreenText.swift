import AppKit
import Vision

enum DeskScreenText {
    /// Keep Vision's reading order and line breaks. Auto-correction can corrupt
    /// command names, error messages and other technical text.
    static func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        // The fast model is suited to high-contrast on-screen text and works
        // on systems where the accurate model cannot initialize its accelerator.
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        let supported = try request.supportedRecognitionLanguages()
        let preferred = Locale.preferredLanguages.compactMap { language in
            supported.first(where: { $0 == language }) ??
                supported.first(where: { $0.split(separator: "-").first == language.split(separator: "-").first })
        }
        if !preferred.isEmpty { request.recognitionLanguages = preferred }
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first?.string
        }.joined(separator: "\n")
    }

    enum CopyResult { case copied, empty, clipboardChanged, failed }

    /// Check ownership immediately before writing. A slow OCR request should
    /// never overwrite a newer copy that the user made while it ran.
    @MainActor static func copy(_ text: String, to pasteboard: NSPasteboard, expectedChange: Int) -> CopyResult {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .empty }
        guard pasteboard.changeCount == expectedChange else { return .clipboardChanged }
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string) else { return .failed }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item]) ? .copied : .failed
    }
}
