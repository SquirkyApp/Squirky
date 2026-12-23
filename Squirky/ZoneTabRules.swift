import Foundation
import CoreGraphics

/// A tab group belongs to an exact area, not just its first constituent zone.
/// Grid coordinates retain their ordered meaning; nil is distinct from an empty grid.
struct DeskZoneTabKey: Hashable {
    let display: Int
    let space: Int
    let layoutID: String
    let zones: [Int]
    let grid: [Int]?

    init(display: Int, space: Int, layoutID: String, zones: [Int], grid: [Int]? = nil) {
        self.display = display
        self.space = space
        self.layoutID = layoutID
        self.zones = Array(Set(zones)).sorted()
        self.grid = grid
    }

    /// Length prefixes make delimiters in a layout ID harmless and preserve every
    /// coordinate, including negative display values and grid nil/empty distinction.
    var id: String {
        let zonePart = zones.map(String.init).joined(separator: ",")
        let gridPart: String
        if let grid {
            gridPart = "a\(grid.count):\(grid.map(String.init).joined(separator: ","))"
        } else {
            gridPart = "n"
        }
        return "d\(display)|s\(space)|l\(layoutID.utf8.count):\(layoutID)|z\(zones.count):\(zonePart)|g\(gridPart)"
    }
}

enum DeskZoneTabRules {
    static let stripHeight: CGFloat = 30

    static func canKeepStrip(verifiedArea: CGRect?, nextArea: CGRect) -> Bool {
        verifiedArea.map { matchesZone($0, zone: nextArea, tolerance: 0.5) } == true
    }

    /// Convert the top of an AX zone (downward Y) to an AppKit overlay frame.
    static func stripRect(in frame: CGRect, desktopTop: CGFloat) -> CGRect? {
        guard finite(frame), desktopTop.isFinite, frame.width >= 150,
              frame.height >= stripHeight else { return nil }
        let result = CGRect(x: frame.minX, y: desktopTop - frame.minY - stripHeight,
                            width: frame.width, height: stripHeight)
        return finite(result) ? result : nil
    }

    /// AX coordinates grow downward. Keep the bottom edge and width unchanged.
    static func contentRect(in zone: CGRect) -> CGRect? {
        guard finite(zone), zone.width >= 150, zone.height >= stripHeight + 80 else { return nil }
        return CGRect(x: zone.minX, y: zone.minY + stripHeight,
                      width: zone.width, height: zone.height - stripHeight)
    }

    /// Release only geometry we still own. Manual movement/resizing wins.
    static func canRestore(_ current: CGRect, reserved: CGRect) -> Bool {
        matchesZone(current, zone: reserved, tolerance: 4)
    }

    /// Growing while still below the strip can make the app or WindowServer
    /// clamp the window against the bottom of the display.
    static func moveBeforeGrowing(from current: CGRect, to target: CGRect) -> Bool {
        (target.minY < current.minY - 1 && target.height > current.height + 1) ||
            (target.minX < current.minX - 1 && target.width > current.width + 1)
    }

    static func canFinishRelease(_ current: CGRect, previous: CGRect, target: CGRect) -> Bool {
        canRestore(current, reserved: previous) ||
            canRestore(current, reserved: CGRect(origin: target.origin, size: previous.size))
    }

    /// A Dock/menu-bar change can alter the zone's visible frame. Migrate only
    /// full-zone geometry or our exact old content frame; manual edits win.
    static func canMigrateReservation(current: CGRect, full: CGRect, previousContent: CGRect?) -> Bool {
        matchesZone(current, zone: full, tolerance: 4) ||
            matchesPartialInset(current, zone: full) ||
            previousContent.map { matchesZone(current, zone: $0, tolerance: 4) } == true
    }

    /// macOS may resize an owned window itself while the Dock changes the
    /// work area. Accept only exact combinations of the old/new zone edges.
    static func matchesDockAdjustedReservation(_ current: CGRect, oldFull: CGRect, newFull: CGRect) -> Bool {
        guard finite(oldFull), finite(newFull), finite(current),
              !matchesZone(oldFull, zone: newFull, tolerance: 4),
              abs(oldFull.minX - newFull.minX) <= 128, abs(oldFull.maxX - newFull.maxX) <= 128,
              abs(oldFull.minY - newFull.minY) <= 128, abs(oldFull.maxY - newFull.maxY) <= 128,
              let oldContent = contentRect(in: oldFull), let newContent = contentRect(in: newFull) else { return false }
        func edge(_ value: CGFloat, matches choices: CGFloat...) -> Bool {
            choices.contains { abs(value - $0) <= 4 }
        }
        return edge(current.minX, matches: oldFull.minX, newFull.minX) &&
            edge(current.maxX, matches: oldFull.maxX, newFull.maxX) &&
            edge(current.minY, matches: oldFull.minY, oldContent.minY, newFull.minY, newContent.minY) &&
            edge(current.maxY, matches: oldFull.maxY, newFull.maxY)
    }

    /// No AX writes/readbacks are needed when both measured and owned frames
    /// already equal the destination. Missing measurements are never success.
    static func reservationIsSettled(observed: CGRect?, expected: CGRect, owned: CGRect?) -> Bool {
        guard let observed, let owned else { return false }
        return matchesZone(observed, zone: expected, tolerance: 4) &&
            matchesZone(owned, zone: expected, tolerance: 4)
    }

    /// The Dock can change the bottom of the work area while applications
    /// independently retain their old height. A previously owned window is
    /// still safe beneath the strip if its top and horizontal edges match.
    /// Bound the bottom difference so an unrelated manual resize cannot be
    /// silently adopted as a stack member.
    static func usableReservedFrame(_ current: CGRect, expected: CGRect) -> Bool {
        guard finite(current), finite(expected), current.height >= 80 else { return false }
        return abs(current.minX - expected.minX) <= 4 &&
            abs(current.maxX - expected.maxX) <= 4 &&
            abs(current.minY - expected.minY) <= 4 &&
            abs(current.maxY - expected.maxY) <= 96
    }

    // Some apps accept the new origin but keep the full height. Admit only
    // this exact partial snap so reconciliation can finish the size change.
    private static func matchesPartialInset(_ window: CGRect, zone: CGRect) -> Bool {
        guard let content = contentRect(in: zone) else { return false }
        return matchesZone(window, zone: CGRect(origin: content.origin, size: zone.size))
    }

    static func matchesStackArea(_ window: CGRect, zone: CGRect) -> Bool {
        matchesZone(window, zone: zone) || matchesPartialInset(window, zone: zone) ||
            contentRect(in: zone).map { matchesZone(window, zone: $0) } == true
    }

    /// Some macOS work-area changes leave a previously reserved stack aligned
    /// to the zone top, with exactly one strip-height missing at the bottom.
    /// Admit this geometry only during multi-window recovery, not normal snapping.
    static func matchesShiftedReservation(_ window: CGRect, zone: CGRect) -> Bool {
        guard let content = contentRect(in: zone) else { return false }
        let shifted = content.offsetBy(dx: 0, dy: -stripHeight)
        return matchesZone(window, zone: shifted)
    }

    static func matchesRecoveryArea(_ window: CGRect, zone: CGRect) -> Bool {
        matchesStackArea(window, zone: zone) || matchesShiftedReservation(window, zone: zone)
    }

    /// Only adopt an existing window when every edge matches a known zone.
    /// Overlap/centering alone must never associate an unrelated window.
    static func matchesZone(_ window: CGRect, zone: CGRect, tolerance: CGFloat = 3) -> Bool {
        guard finite(window), finite(zone), tolerance.isFinite, tolerance >= 0,
              window.width > 0, window.height > 0, zone.width > 0, zone.height > 0 else { return false }
        return abs(window.minX - zone.minX) <= tolerance && abs(window.minY - zone.minY) <= tolerance &&
            abs(window.maxX - zone.maxX) <= tolerance && abs(window.maxY - zone.maxY) <= tolerance
    }

    /// A drag can end in the menu bar, Dock or on the exact outer border.
    /// Keep the hit inside the work area, but never reach into another screen.
    static func resizePoint(_ point: CGPoint, screen: CGRect, work: CGRect) -> CGPoint? {
        guard screen.contains(point), work.width > 1, work.height > 1 else { return nil }
        return CGPoint(x: min(max(point.x, work.minX + 0.5), work.maxX - 0.5),
                       y: min(max(point.y, work.minY + 0.5), work.maxY - 0.5))
    }

    /// Fill the bounding rectangle between anchor and destination, including
    /// intermediate zones. Reject gaps and irregular areas instead of covering
    /// unrelated zones with an ambiguous span.
    static func spanZones(anchor: Int, target: Int, rects: [Int: CGRect]) -> [Int]? {
        guard let first = rects[anchor], let last = rects[target], finite(first), finite(last),
              first.width > 0, first.height > 0, last.width > 0, last.height > 0 else { return nil }
        let bounds = first.union(last)
        let members = rects.keys.filter { id in
            guard let rect = rects[id], finite(rect), rect.width > 0, rect.height > 0 else { return false }
            return rect.minX >= bounds.minX - 1 && rect.maxX <= bounds.maxX + 1 &&
                rect.minY >= bounds.minY - 1 && rect.maxY <= bounds.maxY + 1
        }.sorted()
        guard members.contains(anchor), members.contains(target) else { return nil }
        var area = members.reduce(CGFloat(0)) { $0 + rects[$1]!.width * rects[$1]!.height }
        let tolerance = max(4, bounds.width * bounds.height * 0.002)
        for (index, id) in members.enumerated() {
            for other in members.dropFirst(index + 1) {
                let overlap = rects[id]!.intersection(rects[other]!)
                guard !overlap.isNull else { continue }
                // Adjacent zones can share a one-point edge along an entire
                // display. Count the shared strip once when checking coverage.
                guard min(overlap.width, overlap.height) <= 1 else { return nil }
                area -= overlap.width * overlap.height
            }
        }
        guard abs(area - bounds.width * bounds.height) <= tolerance else { return nil }
        return members
    }

    /// Recovery must include previously used spans, not just single zones.
    /// History supplies candidate areas only; live exact geometry still proves
    /// membership, and invalid/deleted zone numbers cannot create a target.
    static func recoveryZoneSets(singleZones: [Int], remembered: [[Int]]) -> [[Int]] {
        let valid = Set(singleZones)
        var seen = Set<[Int]>()
        return (singleZones.sorted().map { [$0] } + remembered).compactMap { candidate in
            let normalized = Array(Set(candidate)).sorted()
            guard !normalized.isEmpty, Set(normalized).isSubset(of: valid),
                  seen.insert(normalized).inserted else { return nil }
            return normalized
        }
    }

    /// Clamp the original grid span to the last fitting anchor, never truncate it.
    static func gridDrop(row: Int, col: Int, spanRows: Int, spanCols: Int, rows: Int, cols: Int) -> [Int]? {
        guard rows > 0, cols > 0, spanRows > 0, spanCols > 0,
              spanRows <= rows, spanCols <= cols, row >= 0, row < rows, col >= 0, col < cols else { return nil }
        let firstRow = min(row, rows - spanRows), firstCol = min(col, cols - spanCols)
        return [firstRow, firstRow + spanRows - 1, firstCol, firstCol + spanCols - 1]
    }

    static func nextID(after current: UInt32, order: [UInt32], forward: Bool) -> UInt32? {
        var seen = Set<UInt32>()
        let uniqueOrder = order.filter { seen.insert($0).inserted }
        guard let index = uniqueOrder.firstIndex(of: current) else { return nil }
        let offset = forward ? 1 : uniqueOrder.count - 1
        return uniqueOrder[(index + offset) % uniqueOrder.count]
    }

    /// Saved order wins for surviving windows; new members append in snap order.
    /// Deduplicate defensively before view dictionaries/cycling use these IDs.
    static func tabOrder(saved: [UInt32], live: [UInt32]) -> [UInt32] {
        let liveIDs = Set(live)
        var seen = Set<UInt32>()
        return (saved + live).filter { liveIDs.contains($0) && seen.insert($0).inserted }
    }

    /// Destination is the final index, after removing the dragged member.
    static func reorderedIDs(moving id: UInt32, to destination: Int, order: [UInt32]) -> [UInt32]? {
        guard Set(order).count == order.count, order.contains(id),
              destination >= 0, destination < order.count else { return nil }
        var result = order.filter { $0 != id }
        result.insert(id, at: destination)
        return result
    }

    private static func finite(_ frame: CGRect) -> Bool {
        frame.origin.x.isFinite && frame.origin.y.isFinite &&
            frame.width.isFinite && frame.height.isFinite &&
            (frame.origin.x + frame.width).isFinite &&
            (frame.origin.y + frame.height).isFinite
    }
}

/// Retry only during a bounded readiness window, rearmed by a real context change.
struct DeskZoneTabRecoverySchedule {
    private var context: String?
    private var startedAt: TimeInterval = 0
    private(set) var attempts = 0
    var pending: Bool { attempts < delays.count }
    private let delays: [TimeInterval] = [0, 0.5, 1.5, 3, 6, 10]

    mutating func update(context next: String, now: TimeInterval) {
        guard context != next else { return }
        context = next; startedAt = now; attempts = 0
    }
    mutating func reset() { context = nil; attempts = 0 }
    mutating func rebase(context next: String) { if context != nil { context = next } }
    mutating func takeAttempt(now: TimeInterval) -> Bool {
        guard context != nil, attempts < delays.count, now - startedAt >= delays[attempts] else { return false }
        attempts += 1
        return true
    }
}

/// WindowServer can report an intermediate display list while a dock wakes.
/// Require two equal, nonempty observations separated by a quiet interval.
struct DeskTabDisplayGate {
    struct Display: Equatable {
        let uuid: String
        let bounds: CGRect  // Quartz global coordinates, relative to the current primary.
        let scale: CGFloat
        let workArea: CGRect

        func sharesCoordinates(with other: Display?) -> Bool {
            guard let other else { return false }
            return uuid == other.uuid && bounds == other.bounds && scale == other.scale
        }
    }
    typealias Snapshot = [Int: Display]
    private(set) var stable: Snapshot = [:]
    private(set) var waiting = true
    private(set) var waitingForWorkArea = false
    private(set) var asleep = false
    private var candidate: Snapshot?
    private var observedAt: TimeInterval = 0

    mutating func invalidate() { waiting = true; waitingForWorkArea = false; candidate = nil }
    mutating func sleep() { asleep = true; invalidate() }
    mutating func wake() { asleep = false; invalidate() }

    mutating func ready(_ snapshot: Snapshot, now: TimeInterval) -> Bool {
        guard !asleep, !snapshot.isEmpty else { invalidate(); return false }
        if !waiting, snapshot == stable { return true }
        if !waiting || waitingForWorkArea {
            waitingForWorkArea = snapshot.count == stable.count &&
                snapshot.allSatisfy { $0.value.sharesCoordinates(with: stable[$0.key]) }
        }
        waiting = true
        guard candidate == snapshot else {
            candidate = snapshot
            observedAt = now
            return false
        }
        guard now - observedAt >= 0.8 else { return false }
        stable = snapshot
        waiting = false
        waitingForWorkArea = false
        candidate = nil
        return true
    }
}

/// Keep vacant app slots when a window closes. Only a deliberate reorder
/// replaces occupied slots. Window IDs and titles never go to disk.
struct DeskTabHistory: Codable, Equatable {
    private struct Entry: Codable, Equatable {
        var scope: String
        var slots: [String]
    }
    private var entries: [Entry] = []
    var rememberedApps: Set<String> { Set(entries.flatMap(\.slots).map { $0.lowercased() }) }

    mutating func resolve(scope: String, ids: [UInt32], apps: [UInt32: String],
                          explicit: Bool = false) -> [UInt32] {
        let names = ids.compactMap { apps[$0] }
        guard names.count == ids.count, !names.isEmpty else { return ids }
        let active = Set(names)
        // Prefer the exact display/Space/area. A relocated stack can inherit
        // its order from another monitor when at least two apps match.
        let exact = entries.first { $0.scope == scope }
        let inherited = entries.first { active.intersection($0.slots).count >= 2 }
        var slots = exact?.slots ?? inherited?.slots ?? []
        var remaining = ids
        var occupied: [Int] = []
        var result: [UInt32] = []
        for (index, name) in slots.enumerated() {
            guard let match = remaining.firstIndex(where: { apps[$0] == name }) else { continue }
            occupied.append(index)
            result.append(remaining.remove(at: match))
        }
        for id in remaining {
            occupied.append(slots.count)
            guard let app = apps[id] else { return ids }
            slots.append(app)
            result.append(id)
        }
        if explicit {
            for (index, name) in zip(occupied, names) { slots[index] = name }
            result = ids
            // Carry deliberate drags back to a previously visited monitor
            // without changing unrelated groups or the positions of absent apps.
            let display = scope.prefix { $0 != "|" }
            if active.count >= 2 {
                for i in entries.indices where entries[i].scope.prefix(while: { $0 != "|" }) != display {
                    let indices = entries[i].slots.indices.filter { active.contains(entries[i].slots[$0]) }
                    guard indices.count == names.count,
                          indices.map({ entries[i].slots[$0] }).sorted() == names.sorted() else { continue }
                    for (index, name) in zip(indices, names) { entries[i].slots[index] = name }
                }
            }
        }
        guard explicit || exact?.slots != slots else { return result }
        if slots.count > 128 { slots = occupied.map { slots[$0] } }
        entries.removeAll { $0.scope == scope }
        entries.insert(Entry(scope: scope, slots: slots), at: 0)
        entries = Array(entries.prefix(128))
        return result
    }
}

/// A newer snap, a mouse-down, or handoff to another frame writer revokes
/// delayed retries. All changes happen on the main thread.
struct DeskSnapRequests {
    private var pending: [UInt32: UUID] = [:]

    mutating func begin(_ id: UInt32) -> UUID {
        let token = UUID()
        pending[id] = token
        return token
    }

    func owns(_ id: UInt32, _ token: UUID) -> Bool { pending[id] == token }

    mutating func finish(_ id: UInt32, _ token: UUID) {
        if owns(id, token) { cancel(id) }
    }

    mutating func cancel(_ id: UInt32) { pending.removeValue(forKey: id) }
    mutating func cancelAll() { pending.removeAll() }
}

/// An app can repeatedly reject the reserved height. Stop passive refreshes
/// from shrinking and rolling it back forever. A fresh snap rearms the window.
struct DeskReservationAttempts {
    private var attempts: [UInt32: (target: CGRect, count: Int)] = [:]

    mutating func allow(_ id: UInt32, target: CGRect) -> Bool {
        let prior = attempts[id]
        let count = prior?.target == target ? prior?.count ?? 0 : 0
        guard count < 2 else { return false }
        attempts[id] = (target, count + 1)
        return true
    }

    mutating func clear(_ id: UInt32) { attempts.removeValue(forKey: id) }
}

/// Throttle only the periodic fallback. Notifications always refresh directly.
struct DeskTabPollSchedule {
    private var skipped = 0
    mutating func due(inputAge: TimeInterval, settling: Bool) -> Bool {
        if settling || !inputAge.isFinite || inputAge < 8 || skipped >= 3 {
            skipped = 0
            return true
        }
        skipped += 1
        return false
    }
}
