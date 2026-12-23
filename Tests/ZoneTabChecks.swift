import Foundation
import CoreGraphics

func expect(_ value: @autoclosure () -> Bool, _ message: String) {
    precondition(value(), message)
}

func key(_ zones: [Int], grid: [Int]? = nil, layout: String = "Main") -> DeskZoneTabKey {
    DeskZoneTabKey(display: 4, space: 2, layoutID: layout, zones: zones, grid: grid)
}

let exact = key([3, 1, 3, 2])
expect(exact.zones == [1, 2, 3], "Zone sets normalize duplicates and ordering")
expect(exact == key([1, 2, 3]), "Equivalent complete zone sets group together")
expect(exact.id == key([2, 3, 1]).id, "Equivalent groups have deterministic IDs")
expect(key([1]) != key([1, 2]), "Primary zone alone must not merge a spanned group")
expect(key([1, 2]) != key([1, 3]), "Different combined areas must stay separate")
expect(key([-1], grid: [0, 1, 2, 3]) != key([-1], grid: [0, 1, 2, 4]), "Grid bounds are part of group identity")
expect(key([-1], grid: [0, 1, 2, 3]) != key([-1], grid: [1, 0, 2, 3]), "Grid coordinate order retains meaning")
expect(key([-1]) != key([-1], grid: []), "Absent grid differs from an empty grid")
expect(key([-1]).id != key([-1], grid: []).id, "Serialized grid nil and empty remain distinct")
expect(key([1], layout: "Main|z1:2|gn") != key([2]), "Layout delimiters cannot change structural identity")
expect(key([1], layout: "Main|z1:2|gn").id != key([2]).id, "Serialized layout delimiters cannot collide with zones")
expect(key([1], layout: "🖥|日本語").id == key([1], layout: "🖥|日本語").id, "Unicode layout IDs are deterministic")
let otherDisplay = DeskZoneTabKey(display: -4, space: 2, layoutID: "Main", zones: [1])
expect(key([1]) != otherDisplay && key([1]).id != otherDisplay.id, "Display identity includes sign")
let otherSpace = DeskZoneTabKey(display: 4, space: 3, layoutID: "Main", zones: [1])
expect(key([1]) != otherSpace, "Spaces must not share tab groups")

// With an external screen above the primary, Quartz coordinates above its menu
// bar are negative. After making the external display primary, both axes rebase.
let laptop = CGRect(x: 0, y: 0, width: 1440, height: 900)
let upperDisplay = CGRect(x: -400, y: 900, width: 1920, height: 1080)
let laptopPrimary = DisplayCoordinates(screenFrames: [laptop, upperDisplay])
let upperZone = CGRect(x: -400, y: 940, width: 960, height: 1000)
let upperAX = laptopPrimary.axRect(fromAppKit: upperZone)
expect(upperAX == CGRect(x: -400, y: -1040, width: 960, height: 1000), "Upper display snap bounds use negative Quartz Y")
expect(DeskZoneTabRules.stripRect(in: upperAX, desktopTop: laptopPrimary.primaryTop) ==
    CGRect(x: -400, y: 1910, width: 960, height: 30), "Upper-display strip sits at the actual zone top")
expect(upperAX.contains(laptopPrimary.axPoint(fromAppKit: CGPoint(x: -350, y: 1400))), "Upper-display mouse hits the intended AX zone")
let externalPrimary = DisplayCoordinates(screenFrames: [
    CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: 400, y: -900, width: 1440, height: 900)])
let lowerZone = CGRect(x: 400, y: -850, width: 720, height: 810)
expect(externalPrimary.axRect(fromAppKit: lowerZone) == CGRect(x: 400, y: 1120, width: 720, height: 810),
       "Changing primary rebases a laptop zone below the external display")
expect(externalPrimary.axPoint(fromAppKit: CGPoint(x: 300, y: 900)) == CGPoint(x: 300, y: 180),
       "Quartz pointer conversion uses the current primary height")
print("PASS: Snapping, tab placement and hit testing above the primary display and after primary change")

let full = CGRect(x: -2500, y: -300, width: 800, height: 600)
expect(DeskZoneTabRules.stripRect(in: full, desktopTop: 1080) == CGRect(x: -2500, y: 1350, width: 800, height: 30), "AX to AppKit conversion supports negative display coordinates")
expect(DeskZoneTabRules.stripRect(in: CGRect(x: 0, y: 24, width: 150, height: 30), desktopTop: 1080) == CGRect(x: 0, y: 1026, width: 150, height: 30), "Exact minimum strip bounds remain valid")
expect(DeskZoneTabRules.stripRect(in: CGRect(x: 0, y: 0, width: 149, height: 600), desktopTop: 1080) == nil, "Too narrow zones rejected")
expect(DeskZoneTabRules.stripRect(in: CGRect(x: 0, y: 0, width: 800, height: 29), desktopTop: 1080) == nil, "Too short zones rejected")
expect(DeskZoneTabRules.stripRect(in: full, desktopTop: .infinity) == nil, "Non-finite desktop rejected")
expect(DeskZoneTabRules.stripRect(in: CGRect(x: CGFloat.nan, y: 0, width: 800, height: 600), desktopTop: 1080) == nil, "NaN origin rejected")
expect(DeskZoneTabRules.stripRect(in: CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 600), desktopTop: 1080) == nil, "Infinite dimensions rejected")

expect(DeskZoneTabRules.nextID(after: 20, order: [10, 20, 30], forward: true) == 30, "Forward selection follows explicit order")
expect(DeskZoneTabRules.nextID(after: 30, order: [10, 20, 30], forward: true) == 10, "Forward selection wraps")
expect(DeskZoneTabRules.nextID(after: 10, order: [10, 20, 30], forward: false) == 30, "Backward selection wraps")
expect(DeskZoneTabRules.nextID(after: 20, order: [10, 20, 30], forward: false) == 10, "Backward selection follows explicit order")
expect(DeskZoneTabRules.nextID(after: 9, order: [10, 20, 30], forward: true) == nil, "Unknown current ID cannot select a different group member")
expect(DeskZoneTabRules.nextID(after: 10, order: [], forward: true) == nil, "Empty groups have no selection")
expect(DeskZoneTabRules.nextID(after: 10, order: [10], forward: false) == 10, "Single-window selection is stable")
expect(DeskZoneTabRules.nextID(after: 10, order: [10, 10, 20], forward: true) == 20, "Duplicate IDs do not trap cycling on the same window")

print("PASS: Exact tab-group identity, grid nil/order, collision-safe IDs, AX strip geometry, finite/minimum bounds, and stable cyclic selection")

expect(DeskZoneTabRules.reorderedIDs(moving: 10, to: 2, order: [10, 20, 30]) == [20, 30, 10], "Dragging first tab to end preserves all members")
expect(DeskZoneTabRules.reorderedIDs(moving: 30, to: 0, order: [10, 20, 30]) == [30, 10, 20], "Dragging last tab to start inserts at final index")
expect(DeskZoneTabRules.reorderedIDs(moving: 20, to: 1, order: [10, 20, 30]) == [10, 20, 30], "Dropping at current position is stable")
expect(DeskZoneTabRules.reorderedIDs(moving: 99, to: 0, order: [10, 20, 30]) == nil, "A stale dragged member cannot enter a group")
expect(DeskZoneTabRules.reorderedIDs(moving: 10, to: -1, order: [10, 20, 30]) == nil, "Negative insertion rejected")
expect(DeskZoneTabRules.reorderedIDs(moving: 10, to: 3, order: [10, 20, 30]) == nil, "Past-end final insertion rejected")
expect(DeskZoneTabRules.reorderedIDs(moving: 10, to: 1, order: [10, 10, 20]) == nil, "Ambiguous duplicate membership rejected")
expect(DeskZoneTabRules.tabOrder(saved: [30, 10, 20], live: [10, 20, 30]) == [30, 10, 20], "Polling keeps user order despite original snap order")
expect(DeskZoneTabRules.tabOrder(saved: [30, 10, 20], live: [10, 40, 30]) == [30, 10, 40], "Closed members disappear and newly snapped members append")
expect(DeskZoneTabRules.tabOrder(saved: [30, 30, 99], live: [10, 30, 10]) == [30, 10], "Reconciliation deduplicates saved/live IDs and rejects stale IDs")
let reorderedCycle = DeskZoneTabRules.tabOrder(saved: [30, 10, 20], live: [10, 20, 30])
expect(DeskZoneTabRules.nextID(after: 30, order: reorderedCycle, forward: true) == 10, "Forward cycling follows user-reordered tabs")
expect(DeskZoneTabRules.nextID(after: 30, order: reorderedCycle, forward: false) == 20, "Reverse cycling wraps in user-reordered tab order")
print("PASS: Tab drag insertion, stable polling order, removal/new-member reconciliation and stale/invalid order rejection")

expect(DeskZoneTabRules.matchesZone(full, zone: full), "Exact existing windows can recover membership")
expect(DeskZoneTabRules.matchesZone(full.offsetBy(dx: 3, dy: -3), zone: full), "Recovery tolerates small native rounding")
expect(!DeskZoneTabRules.matchesZone(full.offsetBy(dx: 4, dy: 0), zone: full), "Partial overlaps cannot recover membership")
expect(!DeskZoneTabRules.matchesZone(CGRect(x: 0, y: 0, width: 800, height: 600), zone: full), "Same size elsewhere cannot match")
expect(!DeskZoneTabRules.matchesZone(full, zone: full, tolerance: .nan), "Invalid recovery tolerance rejected")
print("PASS: Conservative frame-based stack recovery identity")

expect(DeskZoneTabRules.gridDrop(row: 2, col: 3, spanRows: 2, spanCols: 2, rows: 3, cols: 4) == [1, 2, 2, 3], "Stack spans clamp to a fitting grid anchor")
expect(DeskZoneTabRules.gridDrop(row: 0, col: 1, spanRows: 1, spanCols: 1, rows: 3, cols: 4) == [0, 0, 1, 1], "Single-cell destination remains exact")
expect(DeskZoneTabRules.gridDrop(row: 0, col: 0, spanRows: 4, spanCols: 1, rows: 3, cols: 4) == nil, "Oversized stack span must not truncate")
expect(DeskZoneTabRules.gridDrop(row: -1, col: 0, spanRows: 1, spanCols: 1, rows: 3, cols: 4) == nil, "Invalid grid anchors rejected")
expect(DeskZoneTabRules.gridDrop(row: 0, col: 0, spanRows: 0, spanCols: 1, rows: 3, cols: 4) == nil, "Empty spans rejected")
print("PASS: Whole-stack grid destination sizing and edge clamping")

let rowZones = [1: CGRect(x: 0, y: 0, width: 100, height: 200), 2: CGRect(x: 100, y: 0, width: 100, height: 200), 3: CGRect(x: 200, y: 0, width: 100, height: 200)]
expect(DeskZoneTabRules.spanZones(anchor: 1, target: 3, rects: rowZones) == [1, 2, 3], "Stack resize includes intermediate zones")
expect(DeskZoneTabRules.spanZones(anchor: 2, target: 1, rects: rowZones) == [1, 2], "Stack resize can expand left")
expect(DeskZoneTabRules.spanZones(anchor: 1, target: 1, rects: rowZones) == [1], "Stack can shrink to its anchor zone")
expect(DeskZoneTabRules.spanZones(anchor: 1, target: 3, rects: rowZones.filter { $0.key != 2 }) == nil, "A gap is not a valid rectangular span")
expect(DeskZoneTabRules.spanZones(anchor: 1, target: 9, rects: rowZones) == nil, "Unknown resize destinations rejected")
let joinedEdges = [1: CGRect(x: 0, y: 30, width: 854, height: 1329),
                   2: CGRect(x: 853, y: 30, width: 855, height: 1329),
                   3: CGRect(x: 1708.0664, y: 30, width: 1702.93, height: 1329)]
expect(DeskZoneTabRules.spanZones(anchor: 1, target: 2, rects: joinedEdges) == [1, 2], "A one-point vertical seam must allow click to span")
expect(DeskZoneTabRules.spanZones(anchor: 2, target: 1, rects: joinedEdges) == [1, 2], "A shared edge allows leftward spanning")
expect(DeskZoneTabRules.spanZones(anchor: 1, target: 3, rects: joinedEdges) == [1, 2, 3], "A shared edge still includes intermediate panels")
let rows = joinedEdges.mapValues { CGRect(x: $0.minY, y: $0.minX, width: $0.height, height: $0.width) }
expect(DeskZoneTabRules.spanZones(anchor: 1, target: 2, rects: rows) == [1, 2], "A horizontal seam is also valid")
var largerOverlap = joinedEdges
largerOverlap[2] = CGRect(x: 852, y: 30, width: 856, height: 1329)
expect(DeskZoneTabRules.spanZones(anchor: 1, target: 2, rects: largerOverlap) == nil, "Two-point overlaps still fail")
let overlapZones = [1: CGRect(x: 0, y: 0, width: 150, height: 200), 2: CGRect(x: 100, y: 0, width: 100, height: 200)]
expect(DeskZoneTabRules.spanZones(anchor: 1, target: 2, rects: overlapZones) == nil, "Overlapping zones cannot form a valid span")
print("PASS: Whole-stack rectangular span expansion, contraction, gap and overlap rejection")

let reserved = DeskZoneTabRules.contentRect(in: full)!
expect(reserved == CGRect(x: -2500, y: -270, width: 800, height: 570), "Tab reservation uses downward AX coordinates")
expect(reserved.maxY == full.maxY && reserved.width == full.width, "Reservation preserves bottom and width")
expect(full.height - reserved.height == DeskZoneTabRules.stripHeight, "Exactly one strip height is reserved")
expect(DeskZoneTabRules.matchesStackArea(full, zone: full), "Full-zone snapping can form a stack")
expect(DeskZoneTabRules.matchesStackArea(reserved, zone: full), "Existing exact reserved geometry recovers after restart")
// A snap may apply the inset origin before the application accepts the smaller height.
let spanZone = CGRect(x: 0, y: 30, width: 1708, height: 1329)
let pendingJoin = CGRect(x: 0, y: 60, width: 1708, height: 1329)
expect(DeskZoneTabRules.matchesStackArea(pendingJoin, zone: spanZone), "Full-height arrival below the strip joins an existing span")
expect(DeskZoneTabRules.matchesRecoveryArea(pendingJoin, zone: spanZone), "A partial join survives restart")
expect(DeskZoneTabRules.canMigrateReservation(current: pendingJoin, full: spanZone, previousContent: nil), "Resize a new member once to the reserved height")
for other in [pendingJoin.offsetBy(dx: 10, dy: 0), pendingJoin.offsetBy(dx: 0, dy: 15),
              pendingJoin.insetBy(dx: 8, dy: 0), CGRect(x: 0, y: 60, width: 1708, height: 1314)] {
    expect(!DeskZoneTabRules.matchesRecoveryArea(other, zone: spanZone), "Partial overlap cannot recover an unrelated window")
    expect(!DeskZoneTabRules.canMigrateReservation(current: other, full: spanZone, previousContent: nil), "A manual adjustment cannot be pulled into the stack")
}
let shifted = reserved.offsetBy(dx: 0, dy: -DeskZoneTabRules.stripHeight)
expect(DeskZoneTabRules.matchesRecoveryArea(shifted, zone: full), "Exactly shifted old reservation is eligible for grouped recovery")
expect(!DeskZoneTabRules.matchesStackArea(shifted, zone: full), "Shifted recovery must not broaden normal membership")
expect(!DeskZoneTabRules.matchesRecoveryArea(shifted.offsetBy(dx: 10, dy: 0), zone: full), "Manually moved windows are not recovered")
expect(DeskZoneTabRules.canMigrateReservation(current: shifted, full: full, previousContent: shifted), "Adopted reservation migrates to new content safely")
expect(!DeskZoneTabRules.matchesStackArea(full.offsetBy(dx: 0, dy: 15), zone: full), "Intermediate offset cannot recover as a reserved window")
expect(DeskZoneTabRules.canRestore(reserved, reserved: reserved), "Our exact managed frame can release reservation")
expect(!DeskZoneTabRules.canRestore(reserved.offsetBy(dx: 50, dy: 0), reserved: reserved), "Manual movement prevents restoration")
expect(!DeskZoneTabRules.canRestore(CGRect(x: reserved.minX, y: reserved.minY, width: reserved.width, height: reserved.height - 50), reserved: reserved), "Manual resizing prevents restoration")
expect(DeskZoneTabRules.contentRect(in: CGRect(x: 0, y: 0, width: 800, height: 109)) == nil, "Too-short content cannot acquire a strip")
expect(DeskZoneTabRules.contentRect(in: CGRect(x: CGFloat.infinity, y: 0, width: 800, height: 600)) == nil, "Invalid reservation rejected")
for _ in 0..<3 { expect(DeskZoneTabRules.matchesStackArea(reserved, zone: full), "Reconciliation checks the full area, never adds a second inset") }
print("PASS: Reserved tab content geometry, exact restart matching, idempotence, safe manual-move/resize restoration refusal, minimum bounds")

let movedDockZone = CGRect(x: full.minX, y: full.minY, width: full.width, height: full.height - 80)
expect(DeskZoneTabRules.canMigrateReservation(current: reserved, full: movedDockZone, previousContent: reserved), "Exact old reservation can migrate after Dock changes zone bounds")
expect(DeskZoneTabRules.canMigrateReservation(current: movedDockZone, full: movedDockZone, previousContent: nil), "Newly snapped full-zone frame can acquire a reservation")
expect(!DeskZoneTabRules.canMigrateReservation(current: reserved, full: movedDockZone, previousContent: nil), "Unowned old frame cannot migrate based on overlap")
expect(!DeskZoneTabRules.canMigrateReservation(current: reserved.offsetBy(dx: 50, dy: 0), full: movedDockZone, previousContent: reserved), "Manually moved frame must not be pulled back on a Dock change")
expect(!DeskZoneTabRules.canMigrateReservation(current: CGRect(x: reserved.minX, y: reserved.minY, width: reserved.width, height: reserved.height - 20), full: movedDockZone, previousContent: reserved), "Manually resized frame must not be migrated")
let dockResized = CGRect(x: full.minX, y: full.minY, width: full.width, height: movedDockZone.height)
expect(DeskZoneTabRules.matchesDockAdjustedReservation(dockResized, oldFull: full, newFull: movedDockZone), "System-adjusted frame matches a new work-area edge")
expect(!DeskZoneTabRules.matchesDockAdjustedReservation(dockResized.offsetBy(dx: 12, dy: 0), oldFull: full, newFull: movedDockZone), "Dock migration rejects horizontal manual moves")
expect(!DeskZoneTabRules.matchesDockAdjustedReservation(dockResized.insetBy(dx: 0, dy: 10), oldFull: full, newFull: movedDockZone), "Dock migration rejects arbitrary vertical resizing")
expect(!DeskZoneTabRules.matchesDockAdjustedReservation(dockResized, oldFull: full, newFull: full), "No work-area change means no Dock adjustment")
let sidebarDock = CGRect(x: full.minX + 60, y: full.minY, width: full.width - 60, height: full.height)
let sidebarContent = DeskZoneTabRules.contentRect(in: sidebarDock)!
expect(DeskZoneTabRules.matchesDockAdjustedReservation(sidebarContent, oldFull: full, newFull: sidebarDock), "Side Dock changes keep windows on the exact new edges")
expect(!DeskZoneTabRules.matchesDockAdjustedReservation(sidebarContent.offsetBy(dx: 13, dy: 0), oldFull: full, newFull: sidebarDock), "Unrelated moves are not adopted")
print("PASS: Exact reservation migration across Dock geometry changes without overriding manual window edits")


var recovery = DeskZoneTabRecoverySchedule()
expect(!recovery.takeAttempt(now: 10), "No recovery before a ready context exists")
recovery.update(context: "home:space1:layoutA", now: 10)
expect(recovery.takeAttempt(now: 10), "Initial ready context recovers immediately")
expect(!recovery.takeAttempt(now: 10.1), "Failed readiness does not spin")
recovery.update(context: "home:space1:layoutA", now: 10.2)
expect(recovery.takeAttempt(now: 10.5), "Unchanged refresh preserves retry opportunity")
for time in [11.5, 13.0, 16.0, 20.0] { expect(recovery.takeAttempt(now: time), "Bounded retry after delayed AX/layout readiness") }
expect(!recovery.takeAttempt(now: 1000), "Empty results eventually stop probing")
recovery.update(context: "office:space1:layoutA", now: 1001)
expect(recovery.takeAttempt(now: 1001), "Monitor switch rearms recovery")
recovery.update(context: "office:space2:layoutB", now: 1002)
expect(recovery.takeAttempt(now: 1002), "Display desktop/layout change rearms recovery")
recovery.reset()
recovery.update(context: "office:space2:layoutB", now: 1003)
expect(recovery.takeAttempt(now: 1003), "Explicit find-existing action can retry unchanged context")
print("PASS: Bounded tab recovery after missed readiness, exhausted retries, topology/layout/Space changes and explicit refresh")

// Real regression: a healthy reservation should bypass slow AX frame reads,
// but a Dock change, manual move or missing WindowServer sample cannot do so.
expect(DeskZoneTabRules.reservationIsSettled(observed: reserved, expected: reserved, owned: reserved), "Healthy measured reservations settle without another frame transaction")
expect(!DeskZoneTabRules.reservationIsSettled(observed: nil, expected: reserved, owned: reserved), "Missing snapshot is unknown")
expect(!DeskZoneTabRules.reservationIsSettled(observed: reserved, expected: reserved, owned: nil), "Unowned frame cannot claim a reservation")
expect(!DeskZoneTabRules.reservationIsSettled(observed: reserved.offsetBy(dx: 15, dy: 0), expected: reserved, owned: reserved), "Manual movement requires reconciliation")
expect(!DeskZoneTabRules.reservationIsSettled(observed: reserved, expected: reserved.insetBy(dx: 0, dy: 40), owned: reserved), "Dock/work-area changes cannot reuse stale readiness")
expect(DeskZoneTabRules.usableReservedFrame(CGRect(x: reserved.minX, y: reserved.minY, width: reserved.width, height: reserved.height + 30), expected: reserved), "Dock bottom-edge change keeps already reserved top clear")
expect(!DeskZoneTabRules.usableReservedFrame(reserved.offsetBy(dx: 10, dy: 0), expected: reserved), "Moved window cannot use a stale reservation")
expect(!DeskZoneTabRules.usableReservedFrame(reserved.offsetBy(dx: 0, dy: -30), expected: reserved), "Window underneath strip is not safe")
expect(!DeskZoneTabRules.usableReservedFrame(CGRect(x: reserved.minX, y: reserved.minY, width: reserved.width, height: reserved.height - 120), expected: reserved), "Substantial vertical resize is not adopted")
print("PASS: Measured unchanged reservations avoid AX transactions; missing, moved and changed frames do not")

expect(DeskZoneTabRules.moveBeforeGrowing(from: reserved, to: full), "Last tab moves up before expanding against the display bottom")
expect(DeskZoneTabRules.canKeepStrip(verifiedArea: full, nextArea: full), "Joining an existing group preserves its same-area strip")
expect(!DeskZoneTabRules.canKeepStrip(verifiedArea: nil, nextArea: full), "An unverified stack cannot pre-reserve a newcomer")
expect(!DeskZoneTabRules.canKeepStrip(verifiedArea: full, nextArea: full.offsetBy(dx: 20, dy: 0)), "A different zone cannot reuse the old strip")
expect(!DeskZoneTabRules.moveBeforeGrowing(from: full, to: reserved), "Adding a tab shrinks before moving down")
let raisedSurvivor = CGRect(origin: full.origin, size: reserved.size)
expect(DeskZoneTabRules.canFinishRelease(raisedSurvivor, previous: reserved, target: full), "A partial release can retry without shrinking back")
expect(!DeskZoneTabRules.canFinishRelease(raisedSurvivor.offsetBy(dx: 24, dy: 0), previous: reserved, target: full), "Retry abandons user-moved frames")

let recoverySets = DeskZoneTabRules.recoveryZoneSets(singleZones: [4, 2, 1, 3], remembered: [[2, 1], [1, 2], [1, 99], [], [3, 4]])
expect(recoverySets == [[1], [2], [3], [4], [1, 2], [3, 4]], "Startup recovers remembered rectangular span candidates as well as individual zones, without duplicates or deleted zones")
print("PASS: Restart recovery retains remembered multi-zone candidate areas without broad overlap guessing")

var gate = DeskTabDisplayGate()
let desktop = DeskTabDisplayGate.Display(uuid: "home", bounds: full, scale: 2, workArea: full)
let office = DeskTabDisplayGate.Display(uuid: "office", bounds: full, scale: 2, workArea: full)
let dockMoved = DeskTabDisplayGate.Display(uuid: "home", bounds: full, scale: 2, workArea: movedDockZone)
expect(!gate.ready([5: desktop], now: 0) && gate.ready([5: desktop], now: 1), "Wait for stable startup")
gate.sleep()
expect(!gate.ready([5: office], now: 100), "A display notification cannot resume a sleeping session")
gate.wake()
expect(!gate.ready([:], now: 101) && !gate.ready([5: desktop], now: 102), "Ignore empty and intermediate wake layouts")
expect(!gate.ready([5: office], now: 102.7) && !gate.ready([5: office], now: 103), "Restart settling when macOS reuses a screen number")
expect(gate.ready([5: office], now: 104) && gate.stable[5] == office, "Resume with the final physical display")
expect(!desktop.sharesCoordinates(with: office) && !desktop.sharesCoordinates(with: nil), "Removed and substituted displays lose frame ownership")
expect(desktop.sharesCoordinates(with: dockMoved), "Moving the Dock on the same screen preserves frame ownership")
let repositioned = DeskTabDisplayGate.Display(uuid: "home", bounds: full.offsetBy(dx: 0, dy: -900), scale: 2, workArea: full)
expect(!desktop.sharesCoordinates(with: repositioned), "New desktop origin invalidates previously saved global frames")
var dockGate = DeskTabDisplayGate()
_ = dockGate.ready([5: desktop], now: 0)
expect(dockGate.ready([5: desktop], now: 1), "Initial topology settles")
expect(!dockGate.ready([5: dockMoved], now: 2) && dockGate.waitingForWorkArea, "A Dock-only transition pauses writes without taking strips down")
expect(dockGate.ready([5: dockMoved], now: 3) && !dockGate.waitingForWorkArea, "Dock changes settle independently")
expect(!dockGate.ready([5: desktop], now: 4) && dockGate.waitingForWorkArea, "Returning the Dock keeps prior screen coordinates")
expect(!dockGate.ready([5: office], now: 4.2) && !dockGate.waitingForWorkArea, "A real monitor replacement invalidates prior strip coordinates")
print("PASS: sleep, reused display numbers, transient wake layouts and geometry ownership")

var tabs = DeskTabHistory()
let identities: [UInt32: String] = [1:"a",2:"b",3:"c",4:"d",9:"a",10:"b",11:"c"]
func resolveTabs(_ scope: String, _ ids: [UInt32], drag: Bool = false) -> [UInt32] {
    tabs.resolve(scope: scope, ids: ids, apps: identities, explicit: drag)
}
expect(resolveTabs("home|left", [1,2,3]) == [1,2,3], "First snap order")
expect(resolveTabs("home|left", [3,1,2], drag: true) == [3,1,2], "Manual order wins")
let storedOrder = try JSONEncoder().encode(tabs)
tabs = try JSONDecoder().decode(DeskTabHistory.self, from: storedOrder)
expect(tabs.rememberedApps == ["a", "b", "c"], "Permission suggestions come from persisted tabs")
expect(resolveTabs("home|left", [2,3]) == [3,2], "Closed app leaves a vacant slot")
expect(resolveTabs("home|left", [2,3,9,4]) == [3,9,2,4], "Reopened app reclaims slot and new app appends")
expect(resolveTabs("office|span", [10,11]) == [11,10], "Relocated subset inherits order")
expect(resolveTabs("office|span", [9,10,11]) == [11,9,10], "Late restoration fills the missing slot")
expect(resolveTabs("office|span", [10,9,11], drag: true) == [10,9,11], "Drag at office")
expect(resolveTabs("home|left", [3,2,1,4]) == [2,1,3,4], "Latest order returns home")
let unchanged = tabs
expect(resolveTabs("home|left", [4,3,2,1]) == [2,1,3,4] && tabs == unchanged, "Refresh must be idempotent")
expect(resolveTabs("home|right", [1,9,2], drag: true) == [1,9,2], "Same-app windows can coexist")
expect(resolveTabs("home|right", [9,1,2], drag: true) == [9,1,2], "Duplicate app slots preserve live ordering")
expect(resolveTabs("home|right", [2,9,1]) == [9,1,2], "Duplicate app slots retain session order")
print("PASS: saved tab order, reopening, changing displays, partial recovery and duplicates")

var requests = DeskSnapRequests()
var attempts = DeskReservationAttempts()
var stressGate = DeskTabDisplayGate()
var focus: UInt32 = 1
for cycle in 0..<100 {
    let now = Double(cycle * 10)
    let old = cycle.isMultiple(of: 2) ? desktop : office
    let next = cycle.isMultiple(of: 2) ? office : desktop
    let obsolete = requests.begin(12)
    let fresh = requests.begin(12)
    requests.finish(12, obsolete)
    expect(requests.owns(12, fresh) && !requests.owns(12, obsolete), "A superseded snap cannot remove its successor")
    let other = requests.begin(27)
    requests.cancel(12)
    expect(requests.owns(27, other), "Cancellation must preserve unrelated windows")
    stressGate.sleep()
    requests.cancelAll()
    expect(!requests.owns(27, other), "Sleep invalidates all outstanding retries")
    stressGate.wake()
    expect(!stressGate.ready([5: old], now: now), "A stale first wake observation is never enough")
    expect(!stressGate.ready([:], now: now + 0.25), "A transient empty desktop restarts settling")
    expect(!stressGate.ready([5: next], now: now + 0.5), "Wait for new hardware")
    expect(stressGate.ready([5: next], now: now + 1.6), "The new stable desktop recovers")
    for _ in 0..<10 {
        let order = resolveTabs("home|left", [4,3,2,1])
        expect(order == [2,1,3,4], "Focus changes must not alter the saved order")
        focus = DeskZoneTabRules.nextID(after: focus, order: order, forward: true)!
    }
}
expect(focus == 1, "One thousand switches end at the original tab")
for poll in 0..<1000 {
    expect(attempts.allow(42, target: reserved) == (poll < 2), "A rejected tab inset must not cause a permanent resize loop")
}
expect(attempts.allow(42, target: movedDockZone), "A different destination rearms a rejected reservation")
expect(attempts.allow(7, target: reserved), "A different window has an independent budget")
attempts.clear(42)
expect(attempts.allow(42, target: reserved), "A deliberate fresh snap can retry")
print("PASS: simulated 100 dock wake cycles, 1,000 focus switches, superseded retries and 1,000 refused-reservation polls")

var poll = DeskTabPollSchedule()
let idleTicks = (1...1000).filter { _ in poll.due(inputAge: 60, settling: false) }
expect(idleTicks == Array(stride(from: 4, through: 1000, by: 4)), "Idle fallback must stay bounded")
for _ in 0..<100 {
    expect(!poll.due(inputAge: 12, settling: false), "Throttle when idle")
    expect(poll.due(inputAge: 0, settling: false), "Resume at the first active tick")
    expect(poll.due(inputAge: 60, settling: true), "Never defer recovery or display settling")
}
var settlingRecovery = DeskZoneTabRecoverySchedule()
settlingRecovery.update(context: "wake", now: 0)
while settlingRecovery.takeAttempt(now: 11) {}
expect(!settlingRecovery.pending, "Return to idle after recovery")
settlingRecovery.reset()
expect(settlingRecovery.pending, "Wake restarts fast polling")

let resizeScreen = CGRect(x: -1200, y: 100, width: 1200, height: 900)
let resizeWork = CGRect(x: -1200, y: 180, width: 1200, height: 780)
for point in [CGPoint(x: -1, y: 999), CGPoint(x: -1200, y: 100), CGPoint(x: -5, y: 180)] {
    let hit = DeskZoneTabRules.resizePoint(point, screen: resizeScreen, work: resizeWork)!
    expect(resizeWork.contains(hit) && hit.y > resizeWork.minY, "Edge drops stay inside the zone")
}
expect(DeskZoneTabRules.resizePoint(.init(x: 1, y: 500), screen: resizeScreen, work: resizeWork) == nil,
       "Cross-monitor resize cancels")
expect(DeskZoneTabRules.moveBeforeGrowing(from: CGRect(x: -600, y: 180, width: 600, height: 780), to: resizeWork),
       "Move the right stack left before enlarging")
print("PASS: stack resize at menu bar and Dock edges, leftward expansion and display boundaries")
