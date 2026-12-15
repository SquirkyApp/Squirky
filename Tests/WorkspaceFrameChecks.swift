import CoreGraphics

@main
struct WorkspaceFrameChecks {
    @MainActor
    static func main() async {
        let initial = CGRect(x: 30, y: 60, width: 800, height: 600)
        let target = CGRect(x: -1100, y: -20, width: 640, height: 400)
        var live = initial
        var writes = 0
        var connected = true
        let resize: (CGSize) async -> Void = { live.size = $0; writes += 1 }
        let move: (CGPoint) async -> Void = { live.origin = $0; writes += 1 }
        let result = await DeskWorkspaceFrameWriter.write(target, expected: initial, canWrite: { connected },
                                                           read: { live }, resize: resize, move: move, settle: { _ in })
        precondition(result.attempted && result.frame == target && writes == 2)
        let undo = await DeskWorkspaceFrameWriter.write(initial, expected: target, canWrite: { connected },
                                                         read: { live }, resize: resize, move: move, settle: { _ in })
        precondition(undo.frame == initial && writes == 4)

        live.origin.x += 100
        let userFrame = live
        let stale = await DeskWorkspaceFrameWriter.write(target, expected: initial, canWrite: { connected },
                                                          read: { live }, resize: resize, move: move, settle: { _ in })
        precondition(!stale.attempted && stale.frame == userFrame && writes == 4)

        live = initial
        let partial = await DeskWorkspaceFrameWriter.write(target, expected: initial, canWrite: { connected },
                                                            read: { live }, resize: resize, move: move,
                                                            settle: { _ in connected = false })
        precondition(partial.attempted && partial.frame == CGRect(origin: initial.origin, size: target.size) && writes == 5)
        let unplugged = await DeskWorkspaceFrameWriter.write(target, expected: live, canWrite: { connected },
                                                              read: { live }, resize: resize, move: move, settle: { _ in })
        precondition(!unplugged.attempted && writes == 5)
        connected = true
        live = initial
        let constrained = await DeskWorkspaceFrameWriter.write(target, expected: initial, canWrite: { connected }, read: { live },
                                                                resize: { _ in live.size = CGSize(width: 700, height: 500) },
                                                                move: move, settle: { _ in })
        precondition(constrained.frame == CGRect(origin: target.origin, size: CGSize(width: 700, height: 500)))
        live = initial
        writes = 0
        let sizeOnly = CGRect(origin: initial.origin, size: target.size)
        let resized = await DeskWorkspaceFrameWriter.write(sizeOnly, expected: initial, canWrite: { true },
                                                           read: { live }, resize: resize, move: move, settle: { _ in })
        precondition(resized.frame == sizeOnly && writes == 1, "A resize alone does not reposition the window")
        for _ in 0..<1000 {
            let noChange = await DeskWorkspaceFrameWriter.write(sizeOnly, expected: live, canWrite: { true },
                                                                read: { live }, resize: resize, move: move, settle: { _ in })
            precondition(!noChange.attempted && writes == 1, "Settled frames must not be rewritten")
        }
        print("Workspace frame checks passed: apply, undo, manual move, interrupted resize, disconnected display and constrained app.")
    }
}
