import CoreGraphics

enum DeskWorkspaceFrameWriter {
    static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 &&
            abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
    }

    /// macOS can constrain a window while crossing displays. Retry from its observed frame,
    /// and recheck ownership before every AX write, including between resize and reposition.
    @MainActor
    static func write(_ target: CGRect, expected: CGRect, canWrite: () -> Bool,
                      read: () async -> CGRect?, resize: (CGSize) async -> Void, move: (CGPoint) async -> Void,
                      settle: (UInt64) async -> Void = { try? await Task.sleep(nanoseconds: $0) }) async -> (attempted: Bool, frame: CGRect?) {
        var attempted = false
        for _ in 0..<2 {
            guard let current = await read() else { break }
            if !attempted && !matches(current, expected) { return (false, current) }
            if matches(current, target) { return (attempted, current) }
            if abs(current.width - target.width) > 2 || abs(current.height - target.height) > 2 {
                guard canWrite() else { break }
                attempted = true
                await resize(target.size)
                // Some AX applications acknowledge the resize before committing it.
                await settle(80_000_000)
                guard canWrite(), let resized = await read() else { break }
                // The app may move itself to the requested origin while resizing.
                // Do not send an unnecessary position event, even if the app
                // constrained its size and requires one more bounded attempt.
                if abs(resized.minX - target.minX) <= 2 && abs(resized.minY - target.minY) <= 2 {
                    if matches(resized, target) { return (attempted, resized) }
                    continue
                }
            }
            guard canWrite() else { break }
            attempted = true
            await move(target.origin)
            await settle(90_000_000)
        }
        return (attempted, await read())
    }
}
