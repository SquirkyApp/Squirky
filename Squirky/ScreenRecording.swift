import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers
import Combine

/// Retains the stream until its output delegate confirms the movie is finalized.
final class DeskScreenRecorder: NSObject, ObservableObject {
    static let shared = DeskScreenRecorder()
    @Published private(set) var isBusy = false
    @Published private(set) var isRecording = false
    @Published private(set) var status = "Record a display or app window to MP4. Audio and microphone are off."
    @Published private(set) var lastRecordingURL: URL?
    private var session: AnyObject?
    private var activeRequest: UUID?

    @MainActor func start() {
        guard !isBusy else { return }
        guard #available(macOS 15.0, *) else {
            status = "Screen recording requires macOS 15 or later."; return
        }
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            status = DeskWindowCaptureError.permission.localizedDescription; return
        }
        isBusy = true
        let request = UUID()
        activeRequest = request
        status = "Choose a recording source…"
        Task { @MainActor [self] in
            do {
                guard let target = try await DeskCaptureTargetPicker.choose(includeDisplays: true, action: "Record") else {
                    guard self.activeRequest == request else { return }
                    self.activeRequest = nil
                    self.isBusy = false; self.status = "Recording cancelled."; return
                }
                guard self.activeRequest == request else { return }
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.mpeg4Movie]
                panel.nameFieldStringValue = "Squirky recording.mp4"
                panel.message = "Save a silent screen recording. Use Stop recording in Squirky to finish the file."
                guard panel.runModal() == .OK, let url = panel.url else {
                    self.activeRequest = nil
                    self.isBusy = false; self.status = "Recording cancelled."; return
                }
                let recorder = DeskRecordingSession(target: target, destination: url) { [weak self] event in
                    guard let self, self.activeRequest == request else { return }
                    switch event {
                    case .started:
                        self.isRecording = true
                        self.status = "Recording \(target.title) — use Stop recording to finish."
                    case .finished(let url):
                        self.activeRequest = nil
                        self.lastRecordingURL = url
                        self.isRecording = false; self.isBusy = false; self.session = nil
                        self.status = "Saved recording: \(url.lastPathComponent)"
                    case .failed(let message):
                        self.activeRequest = nil
                        self.isRecording = false; self.isBusy = false; self.session = nil
                        self.status = "Recording failed: \(message)"
                    }
                }
                self.session = recorder
                self.status = "Starting recording…"
                try await recorder.start()
            } catch {
                guard self.activeRequest == request else { return }
                self.activeRequest = nil
                self.session = nil; self.isRecording = false; self.isBusy = false
                self.status = "Recording failed: \(error.localizedDescription)"
            }
        }
    }

    @MainActor func stop() {
        guard #available(macOS 15.0, *), let recorder = session as? DeskRecordingSession, isRecording else { return }
        isRecording = false
        status = "Finishing recording…"
        Task { @MainActor in await recorder.stop() }
    }

    /// Return false while the recording is active/finalizing; quit again once saved.
    @MainActor func approveTermination() -> Bool {
        guard isBusy else { return true }
        if isRecording {
            let alert = NSAlert()
            alert.messageText = "Finish the recording before quitting?"
            alert.informativeText = "Squirky must stay open until the MP4 is saved. Choose Stop recording, then quit after it finishes."
            alert.addButton(withTitle: "Stop recording")
            alert.addButton(withTitle: "Keep recording")
            if alert.runModal() == .alertFirstButtonReturn { stop() }
        }
        return false
    }
}

@available(macOS 15.0, *)
private final class DeskRecordingSession: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    enum Event { case started, finished(URL), failed(String) }
    private let target: DeskCaptureTargetPicker.Target
    private let destination: URL
    private let temporaryURL: URL
    private let event: @MainActor (Event) -> Void
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var completed = false
    private var stopping = false
    private var startWatchdog: DispatchWorkItem?

    init(target: DeskCaptureTargetPicker.Target, destination: URL, event: @escaping @MainActor (Event) -> Void) {
        self.target = target
        self.destination = destination
        self.temporaryURL = destination.deletingLastPathComponent().appendingPathComponent(".Squirky-\(UUID().uuidString).mp4")
        self.event = event
    }

    @MainActor func start() async throws {
        let config = SCStreamConfiguration()
        let width = target.filter.contentRect.width * CGFloat(target.filter.pointPixelScale)
        let height = target.filter.contentRect.height * CGFloat(target.filter.pointPixelScale)
        // H.264 has bounded frame dimensions; scale ultrawide/Retina sources proportionally.
        let scale = min(1, min(3840 / max(1, width), 2160 / max(1, height)))
        config.width = max(2, Int(width * scale) / 2 * 2)
        config.height = max(2, Int(height * scale) / 2 * 2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.showsCursor = true
        config.capturesAudio = false
        config.captureMicrophone = false
        config.ignoreShadowsSingleWindow = true
        let recordingConfig = SCRecordingOutputConfiguration()
        recordingConfig.outputURL = temporaryURL
        recordingConfig.outputFileType = .mp4
        recordingConfig.videoCodecType = .h264
        let recording = SCRecordingOutput(configuration: recordingConfig, delegate: self)
        let capture = SCStream(filter: target.filter, configuration: config, delegate: self)
        try capture.addRecordingOutput(recording)
        output = recording; stream = capture
        let watchdog = DispatchWorkItem { [weak self] in
            self?.fail(NSError(domain: "SquirkyRecording", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The recording did not start. Check Screen Recording access and try again."]))
        }
        startWatchdog = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: watchdog)
        do {
            try await capture.startCapture()
            // A timed-out start can still complete later. Stop that old stream
            // even if the first cleanup raced with startup.
            if completed { try? await capture.stopCapture() }
        }
        catch {
            startWatchdog?.cancel(); startWatchdog = nil
            try? capture.removeRecordingOutput(recording)
            output = nil; stream = nil
            throw error
        }
    }

    @MainActor func stop() async {
        guard !stopping, !completed else { return }
        stopping = true
        do { try await stream?.stopCapture() }
        catch { fail(error) }
        // stopCapture finishes the file asynchronously; keep output/stream alive until delegate callback.
    }

    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor [weak self] in
            guard let self, !self.completed, !self.stopping else { return }
            self.startWatchdog?.cancel(); self.startWatchdog = nil
            self.event(.started)
        }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor [weak self] in self?.finish() }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor [weak self] in self?.fail(error) }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in self?.fail(error) }
    }

    @MainActor private func finish() {
        guard !completed else { return }
        startWatchdog?.cancel(); startWatchdog = nil
        do {
            let manager = FileManager.default
            if manager.fileExists(atPath: destination.path) {
                _ = try manager.replaceItemAt(destination, withItemAt: temporaryURL)
            } else {
                try manager.moveItem(at: temporaryURL, to: destination)
            }
            completed = true; stream = nil; output = nil
            event(.finished(destination))
        } catch { fail(error) }
    }

    @MainActor private func fail(_ error: Error) {
        guard !completed else { return }
        completed = true
        startWatchdog?.cancel(); startWatchdog = nil
        let retainedStream = stream
        stream = nil; output = nil
        Task { try? await retainedStream?.stopCapture() }
        let recovery = FileManager.default.fileExists(atPath: temporaryURL.path)
            ? " A partial recording may be recoverable at \(temporaryURL.path)." : ""
        event(.failed(error.localizedDescription + recovery))
    }
}
