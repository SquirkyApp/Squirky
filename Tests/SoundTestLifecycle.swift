import AppKit
import SwiftUI

// The test runner appends the production DeskAudioSoundTest class. These stubs
// provide a connected, unmuted route without touching CoreAudio or preferences.
struct TestOutput { let id: String; let name: String }
final class DeskAudioController {
    var enabled = true
    var selectedUID = "managed"
    var defaultUID: String? = "managed"
    var outputs = [TestOutput(id: "physical", name: "LS49A950U"), TestOutput(id: "managed", name: "Samsung"), TestOutput(id: "builtin", name: "MacBook Pro Speakers")]
    var muted: Bool? = false
    var effectiveVolume: Double? = 0.5
    func refresh() {}
}
final class DeskAudioDriverSetup {
    static let deviceUID = "managed"
    let installed = true
    let targetUID = "physical"
}
final class SlowSound: NSSound {
    override var duration: TimeInterval { 0.01 }
    override func play() -> Bool { Thread.sleep(forTimeInterval: 0.4); return true }
    override func stop() -> Bool { true }
}
@main struct LifecycleTest {
    static func pump(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }
    static func main() {
        let audio = DeskAudioController()
        let test = DeskAudioSoundTest(makeSound: { SlowSound(contentsOfFile: "/System/Library/Sounds/Glass.aiff", byReference: false) })
        let start = Date()
        test.play(using: audio)
        precondition(Date().timeIntervalSince(start) < 0.2, "Audio startup blocked the caller")
        var ticked = false
        DispatchQueue.main.async { ticked = true }
        pump(0.1)
        precondition(ticked && test.playing, "Main run loop stalled during startup")
        test.stop()
        precondition(!test.playing && test.message == "Test stopped.")
        pump(0.5)
        precondition(!test.playing && test.message == "Test stopped.", "Late startup overwrote Stop")
        test.play(using: audio)
        pump(3.2)
        precondition(!test.playing && test.message.hasPrefix("Test ended."), "Missing delegate left Playing stuck")
        audio.muted = true
        test.play(using: audio)
        precondition(!test.playing && test.message.hasPrefix("Unmute"))
        audio.muted = false
        audio.selectedUID = "builtin"
        audio.defaultUID = "builtin"
        test.play(using: audio)
        precondition(test.playing, "Built-in speakers must be testable too")
        test.stop()
        audio.defaultUID = "managed"
        test.play(using: audio)
        precondition(!test.playing && test.message.hasPrefix("Choose connected"), "Never test a stale selection")
        print("Sound test: nonblocking startup, Stop, stale startup, missing callback timeout, mute guard passed; no audio played")
    }
}
