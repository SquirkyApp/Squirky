import AppKit
import Darwin

/// One directory per transaction. Keep the directory open while checking and
/// executing, and never allow rename to replace an existing directory entry.
struct DeskRenamePlan {
    struct Problem: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
    struct Identity: Equatable {
        let volume: dev_t
        let inode: ino_t
        let birth: timespec
        init(_ info: stat) {
            volume = info.st_dev
            inode = info.st_ino
            birth = info.st_birthtimespec
        }
        static func == (a: Self, b: Self) -> Bool {
            a.volume == b.volume && a.inode == b.inode &&
                a.birth.tv_sec == b.birth.tv_sec && a.birth.tv_nsec == b.birth.tv_nsec
        }
    }
    struct Change {
        let old: String
        let new: String
        let file: Identity
        var inverse: Change { Change(old: new, new: old, file: file) }
    }
    let directory: URL
    private let folder: Identity
    let changes: [Change]

    private static func openDirectory(_ url: URL) throws -> (Int32, Identity) {
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        var info = stat()
        guard fd >= 0, fstat(fd, &info) == 0 else {
            if fd >= 0 { close(fd) }
            throw Problem("Cannot open the selected folder. Check access or choose another folder.")
        }
        return (fd, Identity(info))
    }

    private static func file(_ fd: Int32, _ name: String) throws -> Identity {
        var info = stat()
        guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
              info.st_mode & S_IFMT == S_IFREG else {
            throw Problem("Choose regular files only. Check “\(name)” for changes or links.")
        }
        return Identity(info)
    }

    private static func validate(_ name: String) throws {
        guard !name.isEmpty, !name.hasPrefix("."), name.utf8.count <= 255,
              name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)) == nil
        else { throw Problem("Use a visible file name without path separators or control characters, up to 255 bytes.") }
    }

    static func preview(_ files: [URL], prefix: String = "", find: String = "",
                        replacement: String = "", suffix: String = "") throws -> Self {
        guard let first = files.first, files.count <= 100, first.isFileURL,
              files.allSatisfy({ $0.isFileURL && $0.deletingLastPathComponent().path == first.deletingLastPathComponent().path })
        else { throw Problem("Choose 1–100 files from a single folder.") }
        guard !find.isEmpty || replacement.isEmpty else { throw Problem("Enter the text to replace.") }
        let dir = first.deletingLastPathComponent()
        let (fd, identity) = try openDirectory(dir)
        defer { close(fd) }
        var changes: [Change] = []
        var sources = Set<String>(), targets = Set<String>()
        for url in files {
            let old = url.lastPathComponent
            try validate(old)
            let base = url.deletingPathExtension().lastPathComponent
            let edited = find.isEmpty ? base : base.replacingOccurrences(of: find, with: replacement, options: .literal)
            let stem = prefix + edited + suffix
            let ext = url.pathExtension
            let new = stem + (ext.isEmpty ? "" : "." + ext)
            try validate(new)
            guard sources.insert(old).inserted, targets.insert(new.lowercased()).inserted else {
                throw Problem("Duplicate source or target “\(new)”. Choose a different pattern.")
            }
            let id = try file(fd, old)
            if old != new { changes.append(Change(old: old, new: new, file: id)) }
        }
        guard !changes.isEmpty else { throw Problem("No names would change. Adjust the pattern.") }
        let plan = Self(directory: dir, folder: identity, changes: changes)
        try plan.check(fd)
        return plan
    }

    private func check(_ fd: Int32) throws {
        for change in changes {
            guard try Self.file(fd, change.old) == change.file else {
                throw Problem("“\(change.old)” has been replaced. Preview again.")
            }
            var info = stat()
            guard fstatat(fd, change.new, &info, AT_SYMLINK_NOFOLLOW) == -1, errno == ENOENT else {
                throw Problem("“\(change.new)” is occupied or inaccessible. No files were renamed.")
            }
        }
    }

    private func move(_ change: Change, _ fd: Int32) throws {
        guard try Self.file(fd, change.old) == change.file,
              renameatx_np(fd, change.old, fd, change.new, UInt32(RENAME_EXCL)) == 0 else {
            throw Problem("Cannot rename “\(change.old)”. Check permissions and file names.")
        }
    }

    /// Returns the identity-bound inverse, including when invoked for Undo.
    func apply() throws -> Self {
        let (fd, current) = try Self.openDirectory(directory)
        defer { close(fd) }
        guard current == folder else { throw Problem("The folder changed. Choose your files again.") }
        try check(fd)
        var done: [Change] = []
        do {
            for change in changes {
                try move(change, fd)
                done.append(change.inverse)
            }
        } catch {
            var unfinished: [String] = []
            for change in done.reversed() {
                do { try move(change, fd) } catch { unfinished.append(change.old) }
            }
            if !unfinished.isEmpty {
                throw Problem("Partial rename. Review these files in Finder before continuing.\n" + unfinished.joined(separator: "\n"))
            }
            throw error
        }
        return Self(directory: directory, folder: folder, changes: done.reversed())
    }
}

@MainActor enum DeskBatchRename {
    private static var undo: DeskRenamePlan?
    private static var presenting = false
    static func show() {
        guard !presenting else { return }
        presenting = true
        defer { presenting = false }
        NSApp.activate(ignoringOtherApps: true)
        if let previous = undo {
            let choice = NSAlert()
            choice.messageText = "Batch rename"
            choice.informativeText = "Undo is available until you rename another batch or quit Squirky."
            choice.addButton(withTitle: "Choose files…")
            choice.addButton(withTitle: "Undo last batch…")
            choice.addButton(withTitle: "Cancel")
            switch choice.runModal() {
            case .alertSecondButtonReturn:
                do { try confirm(previous, undoing: true) } catch { NSAlert(error: error).runModal() }
                return
            case .alertFirstButtonReturn: break
            default: return
            }
        }
        let picker = NSOpenPanel()
        picker.allowsMultipleSelection = true
        picker.canChooseDirectories = false
        picker.resolvesAliases = false
        picker.message = "Select up to 100 files from one folder."
        guard picker.runModal() == .OK else { return }
        let edit = NSAlert()
        edit.messageText = "Rename selected files"
        edit.informativeText = "Match exact text in file names. File extensions stay unchanged."
        let fields = ["Prefix", "Find", "Replace with", "Suffix"].map { label -> NSTextField in
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
            field.placeholderString = label
            field.setAccessibilityLabel(label)
            return field
        }
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 120))
        for (index, field) in fields.enumerated() {
            field.setFrameOrigin(NSPoint(x: 0, y: 90 - index * 30))
            view.addSubview(field)
        }
        edit.accessoryView = view
        edit.window.initialFirstResponder = fields.first
        edit.addButton(withTitle: "Preview…")
        edit.addButton(withTitle: "Cancel")
        while edit.runModal() == .alertFirstButtonReturn {
            do {
                let plan = try DeskRenamePlan.preview(picker.urls, prefix: fields[0].stringValue,
                    find: fields[1].stringValue, replacement: fields[2].stringValue, suffix: fields[3].stringValue)
                if try confirm(plan, undoing: false) { return }
            } catch { NSAlert(error: error).runModal() }
        }
    }

    @discardableResult private static func confirm(_ plan: DeskRenamePlan, undoing: Bool) throws -> Bool {
        let alert = NSAlert()
        alert.messageText = undoing ? "Undo the last rename?" : "Rename \(plan.changes.count) file(s)?"
        alert.informativeText = plan.directory.path
        let preview = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 220))
        preview.hasVerticalScroller = true
        let text = NSTextView(frame: preview.bounds)
        text.isEditable = false
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        text.string = plan.changes.map { "\($0.old)\n   → \($0.new)" }.joined(separator: "\n\n")
        text.textColor = .labelColor
        preview.documentView = text
        alert.accessoryView = preview
        alert.addButton(withTitle: undoing ? "Cancel" : "Back")
        alert.addButton(withTitle: undoing ? "Undo" : "Rename")
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        let inverse = try plan.apply()
        undo = undoing ? nil : inverse
        let notice = NSAlert()
        notice.messageText = undoing ? "Original names restored" : "Files renamed"
        notice.informativeText = undoing ? "The last batch was reversed." : "Open Batch Rename again to undo this batch before quitting."
        notice.runModal()
        return true
    }
}
