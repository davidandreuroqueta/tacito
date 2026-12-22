import AVFoundation
import CoreMedia
import Foundation
@preconcurrency import ScreenCaptureKit
import TacitoCore
import TacitoSystem

final class SCKCapture: NSObject, MeetingAudioCapture, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let logName = "system (SCK)"
    let track: WAVTrack
    let queue = DispatchQueue(label: "tacito.sck.control")
    var recovery = CaptureRecovery(
        silence: 10, longestRetry: 30, throttle: RestartThrottle(limit: 3, pause: 20))
    var cutReason: Phrase?
    var onWarning: ((Phrase) -> Void)?
    private let bundles: [String]
    private var stream: SCStream?

    init(track: WAVTrack, bundles: [String]) {
        self.track = track
        self.bundles = bundles
    }

    func start() async throws {
        let opened = try await open()
        await onQueue { self.use(opened) }
    }

    func stop() async {
        let last = await onQueue {
            self.recovery.end()
            return self.takeStream()
        }
        try? await last?.stopCapture()
    }

    func watch() {
        queue.async { [weak self] in
            self?.watchBlocks(stalledReason: L10n.phrase("10 s without audio from ScreenCaptureKit"))
        }
    }

    func reattach(reason: Phrase, attempt: CaptureRecovery.Attempt) {
        cutReason = cutReason ?? reason
        let previous = takeStream()
        Task {
            try? await previous?.stopCapture()
            do {
                let opened = try await self.open()
                let isUsed = await self.onQueue {
                    guard self.recovery.isCurrent(attempt) else { return false }
                    self.use(opened)
                    return true
                }
                if !isUsed { try? await opened.stopCapture() }
            } catch {
                await self.onQueue {
                    if self.recovery.isCurrent(attempt) { self.retry(reason: reason, after: error) }
                }
            }
        }
    }

    private func open() async throws -> SCStream {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let screen = content.displays.first else { throw CA.error(-10, L10n.phrase("no screen")) }
        let apps = content.applications.filter { app in
            bundles.contains { app.bundleIdentifier.lowercased().hasPrefix($0.lowercased()) }
        }
        guard !apps.isEmpty else { throw CA.error(-11, L10n.phrase("the meeting app is not open")) }
        let filter = SCContentFilter(display: screen, including: apps, exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 1
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let opened = SCStream(filter: filter, configuration: configuration, delegate: self)
        try opened.addStreamOutput(self, type: .audio, sampleHandlerQueue: DispatchQueue(label: "tacito.sck"))
        try await opened.startCapture()
        Log.write("system (SCK): capturing \(apps.map { $0.bundleIdentifier })")
        return opened
    }

    private func use(_ opened: SCStream) {
        stream = opened
        recovery.started(now: Clock.now)
    }

    private func takeStream() -> SCStream? {
        defer { stream = nil }
        return stream
    }

    private func onQueue<Value: Sendable>(_ body: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: body()) }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio { _ = track.receive(sampleBuffer) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let cut = ObjectIdentifier(stream)
        queue.async { [weak self] in
            guard let self, let current = self.stream, ObjectIdentifier(current) == cut else { return }
            self.stream = nil
            self.reportCut(by: error)
        }
    }

    private func reportCut(by error: Error) {
        let reason = L10n.phrase("The meeting audio (ScreenCaptureKit) was cut off: %@", PhraseArgument(error))
        if cutReason == nil { onWarning?(reason) }
        if (error as? SCStreamError)?.code == .userStopped {
            recovery.end()
        } else {
            schedule(reason: PhraseArgument(error).phrase)
        }
    }
}
