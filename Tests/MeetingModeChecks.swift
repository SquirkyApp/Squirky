import Foundation

@main struct MeetingModeChecks {
    @MainActor static func main() {
        var paused = false
        let meeting = DeskMeetingMode(paused: { paused })
        meeting.refresh()
        precondition(!meeting.input.isEmpty && !meeting.output.isEmpty)
        meeting.start(minutes: 7)
        precondition(meeting.until == nil)
        paused = true
        meeting.start(minutes: 60)
        precondition(meeting.until == nil)
        paused = false
        meeting.start(minutes: 30)
        precondition((1795...1801).contains(meeting.until!.timeIntervalSinceNow))
        meeting.start(minutes: 60)
        precondition((3595...3601).contains(meeting.until!.timeIntervalSinceNow))
        meeting.stop()
        meeting.stop()
        precondition(meeting.until == nil)
        print("Meeting mode checks passed for read-only device names, pause, timed idle assertions, replacement and release.")
    }
}
