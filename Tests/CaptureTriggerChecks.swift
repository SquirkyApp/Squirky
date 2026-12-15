import Foundation
var singles = 0
var doubles = 0
let trigger = DeskCaptureTrigger(interval: 0.04, single: { singles += 1 }, double: { doubles += 1 })
func tick() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08)) }
trigger.press(); tick()
precondition(singles == 1 && doubles == 0)
trigger.press(); trigger.press(); tick()
precondition(singles == 1 && doubles == 1)
trigger.press(); trigger.cancel(); tick()
precondition(singles == 1 && doubles == 1)
trigger.press(); tick()
precondition(singles == 2 && doubles == 1)
print("PASS: single press, double press cancels single, cancellation, repeat use")
