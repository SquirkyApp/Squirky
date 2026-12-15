import AppKit

@main
struct AIToolSwitcherChecks {
    @MainActor static func main() {
        let order = DeskAIToolCycle.order
        let running = Set(order)
        let direct = DeskAIToolSwitcher.Target.allCases.flatMap(\.identifiers)
        precondition(direct + [DeskAIToolCycle.xcodeBundle] == order)
        var cycle = DeskAIToolCycle()
        precondition(Set(order).count == order.count)
        precondition(cycle.next(running: [], frontmost: nil) == nil)
        precondition(cycle.next(running: running, frontmost: nil) == order[0])
        for index in order.indices {
            precondition(cycle.next(running: running, frontmost: order[index]) == order[(index + 1) % order.count])
        }
        precondition(cycle.next(running: [order[2]], frontmost: order[2]) == order[2])
        cycle.observed(order[1])
        cycle.observed("com.elgato.StreamDeck")
        precondition(cycle.next(running: running, frontmost: "org.squirky.app") == order[2])
        precondition(cycle.next(running: running, frontmost: order[3]) == order[4])
        // Ignore stale activation events until the requested foreground app has arrived.
        cycle.requested(order[2])
        cycle.observed(order[0])
        precondition(cycle.awaiting == order[2] && cycle.lastActive == order[1])
        cycle.observed(order[2])
        precondition(cycle.awaiting == nil && cycle.lastActive == order[2])
        precondition(cycle.next(running: [order[0], order[3]], frontmost: nil) == order[3])
        cycle.requested(order[3])
        cycle.timedOut()
        precondition(cycle.lastActive == order[2] && cycle.awaiting == nil)
        print("AI app ordering, activation handoff, absent apps, wraparound, and launch churn passed.")
    }
}
