import AppKit
import Foundation

/// Editable captures retain their original pixels separately from Macshot annotations.
final class DeskScreenshotDocument {
    let id: UUID
    var title: String
    var image: NSImage
    var annotations: [Annotation]
    var comments: [DeskScreenshotComment]

    init(id: UUID = UUID(), title: String = "Screenshot", image: NSImage,
         annotations: [Annotation] = [], comments: [DeskScreenshotComment] = []) {
        self.id = id
        self.title = title
        self.image = image.copy() as? NSImage ?? image
        if let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            self.image.size = NSSize(width: pixels.width, height: pixels.height)
        }
        self.annotations = annotations
        self.comments = comments
    }
}

struct DeskScreenshotComment: Codable, Identifiable {
    var id: UUID
    var x: Double
    var y: Double
    var text: String
    var resolved: Bool
    var createdAt: Date

    init(id: UUID = UUID(), x: Double, y: Double, text: String,
         resolved: Bool = false, createdAt: Date = Date()) {
        self.id = id; self.x = x; self.y = y; self.text = text
        self.resolved = resolved; self.createdAt = createdAt
    }
}

struct DeskScreenshotEntry: Identifiable {
    let id: UUID
    let title: String
    let updatedAt: Date
}

enum DeskScreenshotStorageError: LocalizedError {
    case invalidImage, invalidDocument, unsupportedVersion, unsafePath
    var errorDescription: String? {
        switch self {
        case .invalidImage: return "The screenshot image is unreadable or exceeds the supported size."
        case .invalidDocument: return "This editable capture is incomplete or damaged. Its saved files have not been changed."
        case .unsupportedVersion: return "This capture was saved by a newer version of Squirky."
        case .unsafePath: return "This capture contains an unexpected file path."
        }
    }
}

enum DeskScreenshotRetention: Int, CaseIterable {
    case forever = 0, day = 1, week = 7, month = 30
    static let preference = "Squirky.Screenshots.keepDays"
    static var current: Self {
        Self(rawValue: UserDefaults.standard.integer(forKey: preference)) ?? .forever
    }
    var label: String {
        switch self {
        case .forever: return "Forever"
        case .day: return "1 day"
        default: return "\(rawValue) days"
        }
    }
}

/// Each save writes a complete immutable revision, then atomically switches a tiny
/// pointer. A failed write leaves the previous revision readable, including its PNG.
/// Only UUID path components are accepted from disk; there are no external paths.
final class DeskScreenshotLibrary {
    let root: URL
    private let lock = NSRecursiveLock()
    private let fm = FileManager.default
    private var openDocuments = Set<UUID>()
    private let maximumSidecarBytes = 32 * 1024 * 1024
    private let maximumAnnotations = 10_000
    private let maximumComments = 10_000

    private struct Metadata: Codable {
        let version: Int
        let id: UUID
        let title: String
        let updatedAt: Date
        let comments: [DeskScreenshotComment]
    }

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Squirky/Screenshots", isDirectory: true)
    }

    /// Clipboard-only affects automatic capture, never an explicit Save editable.
    func saveNewCapture(_ document: DeskScreenshotDocument, clipboardOnly: Bool) throws -> Bool {
        guard !clipboardOnly else { return false }
        try save(document)
        return true
    }

    func setOpen(_ id: UUID, _ open: Bool) {
        lock.lock(); defer { lock.unlock() }
        if open { openDocuments.insert(id) } else { openDocuments.remove(id) }
    }

    /// Retention is per document, counted from its last save. Move complete
    /// expired folders to Trash, preserving recovery revisions as a unit.
    func prune(_ policy: DeskScreenshotRetention, now: Date = Date(),
               shouldContinue: () -> Bool = { true },
               trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws -> Int {
        guard policy != .forever, fm.fileExists(atPath: root.path) else { return 0 }
        try rejectSymlink(root)
        let cutoff = now.addingTimeInterval(-Double(policy.rawValue) * 86400)
        let folders = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        var count = 0
        for folder in folders {
            guard shouldContinue() else { break }
            guard let id = UUID(uuidString: folder.lastPathComponent), id.uuidString == folder.lastPathComponent else { continue }
            // Serialize only one document at a time with editor opens and saves.
            lock.lock(); defer { lock.unlock() }
            guard !openDocuments.contains(id), (try? eligible(id, folder: folder, before: cutoff)) == true,
                  shouldContinue() else { continue }
            try trash(folder)
            count += 1
        }
        return count
    }

    private func eligible(_ id: UUID, folder: URL, before cutoff: Date) throws -> Bool {
        try rejectSymlink(root)
        let current = try currentRevision(id: id)
        guard try readMetadata(at: current, id: id).updatedAt < cutoff,
              Set(try fm.contentsOfDirectory(atPath: folder.path)) == ["current", "revisions"] else { return false }
        let revisions = try fm.contentsOfDirectory(at: current.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        let names: Set<String> = ["original.png", "annotations.json", "metadata.json"]
        guard !revisions.isEmpty else { return false }
        for revision in revisions {
            try rejectSymlink(revision)
            guard UUID(uuidString: revision.lastPathComponent)?.uuidString == revision.lastPathComponent,
                  Set(try fm.contentsOfDirectory(atPath: revision.path)) == names,
                  try readMetadata(at: revision, id: id).updatedAt < cutoff else { return false }
            for name in names {
                let file = revision.appendingPathComponent(name)
                guard try fm.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType == .typeRegular else { return false }
            }
        }
        return true
    }

    func save(_ document: DeskScreenshotDocument) throws {
        lock.lock(); defer { lock.unlock() }
        guard document.title.utf8.count <= 16_384,
              document.annotations.count <= maximumAnnotations,
              document.comments.count <= maximumComments,
              document.comments.allSatisfy(Self.validComment) else { throw DeskScreenshotStorageError.invalidDocument }
        guard let cg = document.image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cg.width > 0, cg.height > 0,
              Double(cg.width) * Double(cg.height) <= Double(SavedCaptureValidation.maximumImagePixels) else {
            throw DeskScreenshotStorageError.invalidImage
        }
        let bitmap = NSBitmapImageRep(cgImage: cg)
        guard let png = bitmap.representation(using: .png, properties: [:]),
              png.count <= SavedCaptureValidation.maximumImageBytes else { throw DeskScreenshotStorageError.invalidImage }
        guard let annotations = AnnotationSerializer.encode(document.annotations),
              annotations.count <= maximumSidecarBytes,
              AnnotationSerializer.decode(annotations, requireAll: true)?.count == document.annotations.count else {
            throw DeskScreenshotStorageError.invalidDocument
        }
        let metadata = Metadata(version: 1, id: document.id, title: document.title,
                                updatedAt: Date(), comments: document.comments)
        let metadataData = try JSONEncoder().encode(metadata)
        guard metadataData.count <= maximumSidecarBytes else { throw DeskScreenshotStorageError.invalidDocument }
        try rejectSymlink(root)
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let folder = root.appendingPathComponent(document.id.uuidString, isDirectory: true)
        try rejectSymlink(folder)
        try ensureDirectory(folder)
        let revisions = folder.appendingPathComponent("revisions", isDirectory: true)
        try rejectSymlink(revisions)
        try ensureDirectory(revisions)
        let revisionID = UUID().uuidString
        let revision = revisions.appendingPathComponent(revisionID, isDirectory: true)
        try fm.createDirectory(at: revision, withIntermediateDirectories: false)
        var committed = false
        defer { if !committed { try? fm.removeItem(at: revision) } }
        try png.write(to: revision.appendingPathComponent("original.png"), options: .atomic)
        try annotations.write(to: revision.appendingPathComponent("annotations.json"), options: .atomic)
        try metadataData.write(to: revision.appendingPathComponent("metadata.json"), options: .atomic)
        let pointer = folder.appendingPathComponent("current")
        try rejectSymlink(pointer)
        try Data(revisionID.utf8).write(to: pointer, options: .atomic)
        committed = true
    }

    func load(id: UUID) throws -> DeskScreenshotDocument {
        lock.lock(); defer { lock.unlock() }
        let revision = try currentRevision(id: id)
        let metadata = try readMetadata(at: revision, id: id)
        let png = try readBounded(revision.appendingPathComponent("original.png"), limit: SavedCaptureValidation.maximumImageBytes)
        guard let image = SavedCaptureValidation.image(png) else { throw DeskScreenshotStorageError.invalidImage }
        let annotationData = try readBounded(revision.appendingPathComponent("annotations.json"), limit: maximumSidecarBytes)
        guard let annotations = AnnotationSerializer.decode(annotationData, requireAll: true),
              annotations.count <= maximumAnnotations else { throw DeskScreenshotStorageError.invalidDocument }
        return DeskScreenshotDocument(id: id, title: metadata.title, image: image,
                                      annotations: annotations, comments: metadata.comments)
    }

    func entries() throws -> [DeskScreenshotEntry] {
        lock.lock(); defer { lock.unlock() }
        guard fm.fileExists(atPath: root.path) else { return [] }
        let folders = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        return folders.compactMap { folder -> DeskScreenshotEntry? in
            guard let id = UUID(uuidString: folder.lastPathComponent),
                  let revision = try? currentRevision(id: id),
                  let metadata = try? readMetadata(at: revision, id: id) else { return nil }
            return DeskScreenshotEntry(id: id, title: metadata.title, updatedAt: metadata.updatedAt)
        }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func currentRevision(id: UUID) throws -> URL {
        try rejectSymlink(root)
        let folder = root.appendingPathComponent(id.uuidString, isDirectory: true)
        try rejectSymlink(folder)
        let pointerData = try readBounded(folder.appendingPathComponent("current"), limit: 36)
        guard let text = String(data: pointerData, encoding: .utf8),
              let revisionID = UUID(uuidString: text), text == revisionID.uuidString else {
            throw DeskScreenshotStorageError.unsafePath
        }
        let revisions = folder.appendingPathComponent("revisions", isDirectory: true)
        try rejectSymlink(revisions)
        let revision = revisions.appendingPathComponent(revisionID.uuidString, isDirectory: true)
        try rejectSymlink(revision)
        return revision
    }

    private func readMetadata(at revision: URL, id: UUID) throws -> Metadata {
        let data = try readBounded(revision.appendingPathComponent("metadata.json"), limit: maximumSidecarBytes)
        let metadata = try JSONDecoder().decode(Metadata.self, from: data)
        guard metadata.version == 1 else { throw DeskScreenshotStorageError.unsupportedVersion }
        guard metadata.id == id, metadata.title.utf8.count <= 16_384,
              metadata.updatedAt.timeIntervalSince1970.isFinite,
              metadata.comments.count <= maximumComments,
              metadata.comments.allSatisfy(Self.validComment) else { throw DeskScreenshotStorageError.invalidDocument }
        return metadata
    }

    private static func validComment(_ comment: DeskScreenshotComment) -> Bool {
        comment.x.isFinite && comment.y.isFinite && comment.x >= 0 && comment.y >= 0
        && comment.x <= Double(SavedCaptureValidation.maximumCoordinate)
        && comment.y <= Double(SavedCaptureValidation.maximumCoordinate)
        && comment.text.utf8.count <= 1_000_000 && comment.createdAt.timeIntervalSince1970.isFinite
    }

    private func ensureDirectory(_ url: URL) throws {
        if fm.fileExists(atPath: url.path) {
            guard try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory else {
                throw DeskScreenshotStorageError.unsafePath
            }
        } else {
            try fm.createDirectory(at: url, withIntermediateDirectories: false)
        }
    }

    private func rejectSymlink(_ url: URL) throws {
        if let type = try? fm.attributesOfItem(atPath: url.path)[.type],
           type as? FileAttributeType == .typeSymbolicLink { throw DeskScreenshotStorageError.unsafePath }
    }

    private func readBounded(_ url: URL, limit: Int) throws -> Data {
        try rejectSymlink(url)
        let attributes = try fm.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.int64Value >= 0,
              size.int64Value <= Int64(limit) else { throw DeskScreenshotStorageError.invalidDocument }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= limit else { throw DeskScreenshotStorageError.invalidDocument }
        return data
    }
}
