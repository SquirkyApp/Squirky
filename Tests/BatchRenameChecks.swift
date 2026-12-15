import Foundation

@main struct BatchRenameChecks {
    static func rejected(_ operation: () throws -> Void) {
        do { try operation(); preconditionFailure("Unexpectedly accepted unsafe rename") }
        catch { precondition(error is DeskRenamePlan.Problem) }
    }

    static func main() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("squirky-rename-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        func path(_ name: String) -> URL { folder.appendingPathComponent(name) }
        func write(_ name: String, _ value: String) throws { try Data(value.utf8).write(to: path(name)) }
        func read(_ name: String) -> String? { try? String(contentsOf: path(name), encoding: .utf8) }
        try write("draft 1.pdf", "one")
        try write("draft 2.pdf", "two")
        let pair = [path("draft 1.pdf"), path("draft 2.pdf")]
        let plan = try DeskRenamePlan.preview(pair, prefix: "A-", find: "draft", replacement: "proof", suffix: "-ok")
        precondition(plan.changes.map(\.new) == ["A-proof 1-ok.pdf", "A-proof 2-ok.pdf"])
        precondition(read("draft 1.pdf") == "one" && read("A-proof 1-ok.pdf") == nil)
        let undo = try plan.apply()
        precondition(read("A-proof 2-ok.pdf") == "two" && read("draft 2.pdf") == nil)
        try write("draft 2.pdf", "later")
        rejected { _ = try undo.apply() }
        precondition(read("draft 2.pdf") == "later" && read("A-proof 1-ok.pdf") == "one")
        try fm.removeItem(at: pair[1])
        _ = try undo.apply()
        precondition(read("draft 1.pdf") == "one" && read("draft 2.pdf") == "two")
        rejected { _ = try DeskRenamePlan.preview(pair, prefix: "../escape/") }
        rejected { _ = try DeskRenamePlan.preview(pair, prefix: "unsafe\u{0}/") }
        rejected { _ = try DeskRenamePlan.preview(pair, find: "2", replacement: "1") }
        rejected { _ = try DeskRenamePlan.preview(pair, prefix: ".") }
        rejected { _ = try DeskRenamePlan.preview(pair) }
        rejected { _ = try DeskRenamePlan.preview([folder], prefix: "X") }
        try fm.createSymbolicLink(at: path("linked"), withDestinationURL: pair[0])
        rejected { _ = try DeskRenamePlan.preview([path("linked")], prefix: "copy-") }
        try fm.createSymbolicLink(at: path("A-proof 2-ok.pdf"), withDestinationURL: path("absent"))
        rejected { _ = try plan.apply() }
        precondition(read("draft 1.pdf") == "one")
        try fm.removeItem(at: path("A-proof 2-ok.pdf"))
        let again = try plan.apply()
        try fm.moveItem(at: path("A-proof 2-ok.pdf"), to: path("moved"))
        try write("A-proof 2-ok.pdf", "different")
        rejected { _ = try again.apply() }
        precondition(read("A-proof 2-ok.pdf") == "different" && read("A-proof 1-ok.pdf") == "one")
        try write("README", "notes")
        let noExt = try DeskRenamePlan.preview([path("README")], suffix: "-copy")
        precondition(noExt.changes.first?.new == "README-copy")
        print("PASS: rename preview, extension preservation, undo, identity, traversal, no overwrites, symlinks and preflight")
    }
}
