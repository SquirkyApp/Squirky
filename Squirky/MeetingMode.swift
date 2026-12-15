import AppKit
import CoreAudio
import SwiftUI

/// Reading default device names needs no audio stream or microphone recording.
enum DeskMeetingDevices {
    static func name(input: Bool) -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &device) == noErr, device != kAudioObjectUnknown else {
            return "Unavailable"
        }
        address.mSelector = kAudioDevicePropertyDeviceIsAlive
        var alive: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &alive) == noErr, alive == 1 else {
            return "Unavailable"
        }
        address.mSelector = kAudioObjectPropertyName
        var name: CFString = "" as CFString
        size = UInt32(MemoryLayout<CFString>.size)
        let result = withUnsafeMutablePointer(to: &name) { pointer in
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, pointer)
        }
        return result == noErr ? name as String : "Unavailable"
    }
}

@MainActor
final class DeskMeetingMode: ObservableObject {
    @Published private(set) var until: Date?
    @Published private(set) var input = ""
    @Published private(set) var output = ""
    @Published private(set) var launchError: String?
    private var activity: NSObjectProtocol?
    private var timer: Timer?

    private let paused: () -> Bool

    init(paused: @escaping () -> Bool = { UserDefaults.standard.bool(forKey: "Squirky.Paused") }) {
        self.paused = paused
    }

    func refresh() {
        input = DeskMeetingDevices.name(input: true)
        output = DeskMeetingDevices.name(input: false)
    }

    func start(minutes: Int) {
        guard !paused(), [30, 60, 90, 120].contains(minutes) else { return }
        stop()
        refresh()
        activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled],
                                                         reason: "Squirky meeting")
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        until = end
        let expiry = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard self?.until == end else { return }
                self?.stop()
            }
        }
        timer = expiry
        RunLoop.main.add(expiry, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        until = nil
    }

    func launch(_ url: URL) {
        launchError = nil
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { [weak self] _, error in
            Task { @MainActor in self?.launchError = error?.localizedDescription }
        }
    }
}

@MainActor
struct DeskMeetingPanel: View {
    @ObservedObject var meeting: DeskMeetingMode
    @AppStorage("Squirky.Paused") private var paused = false
    @State private var minutes = 60
    private let apps = [("Teams", "com.microsoft.teams2"), ("Zoom", "us.zoom.xos"),
                        ("Webex", "com.cisco.webex2"), ("FaceTime", "com.apple.FaceTime")]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label(meeting.output, systemImage: "speaker.wave.2")
                Label(meeting.input, systemImage: "mic")
                Spacer()
                Button("Check devices", action: meeting.refresh)
                Menu("Open app") {
                    ForEach(apps, id: \.1) { app in
                        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.1)
                        Button(app.0) { if let url { meeting.launch(url) } }.disabled(url == nil)
                    }
                }.fixedSize()
            }.lineLimit(1)
            Text("These are macOS defaults. Verify your call app’s own settings and refresh the preview after opening it.")
                .font(.caption).foregroundColor(.secondary)
            if let error = meeting.launchError { Text(error).font(.caption).foregroundColor(.red) }
            HStack {
                if let end = meeting.until {
                    Text("Preventing idle sleep until \(end, style: .time).")
                    Spacer()
                    Button("End meeting mode", action: meeting.stop)
                } else {
                    Picker("Prevent idle sleep", selection: $minutes) {
                        ForEach([30,60,90,120], id: \.self) { Text("\($0) min").tag($0) }
                    }.fixedSize()
                    Spacer()
                    Button("Start meeting mode") { meeting.start(minutes: minutes) }.disabled(paused)
                }
            }
        }.onAppear(perform: meeting.refresh)
    }
}
