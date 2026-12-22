import AVFoundation
import CoreAudio
import Foundation
import TacitoCore
import TacitoSystem

final class SystemAudioCapture: MeetingAudioCapture, @unchecked Sendable {
    enum Mode {
        case processes(bundles: [String])
        case global
    }

    let logName = "system"
    let track: WAVTrack
    let mode: Mode
    var setup: TapAggregate?
    var ioProc: AudioDeviceIOProcID?
    var listeners: [CA.Listener] = []
    var setupListeners: [CA.Listener] = []
    let queue = DispatchQueue(label: "tacito.system-audio")
    var recovery = CaptureRecovery(
        silence: 5, longestRetry: 8, throttle: RestartThrottle(limit: 3, pause: 20))
    var cutReason: Phrase?
    var history: [String] = []
    var onWarning: ((Phrase) -> Void)?

    init(track: WAVTrack, mode: Mode) {
        self.track = track
        self.mode = mode
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.setUp()
                    self.listenForTheWholeRecording()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.recovery.end()
                for listener in self.listeners { listener.remove() }
                self.listeners = []
                self.tearDown()
                continuation.resume()
            }
        }
    }

    func watch() {
        queue.async { [weak self] in
            guard let self else { return }
            self.watchBlocks(stalledReason: L10n.phrase("5 s without tap blocks"))
            guard !self.recovery.isOver, !self.recovery.isPending, let setup = self.setup else { return }
            if let stream = CA.read(setup.tap, kAudioTapPropertyFormat, AudioStreamBasicDescription()),
                stream.mSampleRate > 0,
                stream.mSampleRate != setup.format.sampleRate || stream.mChannelsPerFrame != setup.format.channelCount
            {
                self.schedule(reason: L10n.phrase("different tap format (%lld Hz)", Int(stream.mSampleRate)))
            }
        }
    }

    func listenForTheWholeRecording() {
        listeners = [
            CA.Listener(CA.system, kAudioHardwarePropertyDefaultOutputDevice, queue: queue) { [weak self] in
                self?.schedule(reason: L10n.phrase("default output changed"))
            },
            CA.Listener(CA.system, kAudioHardwarePropertyProcessObjectList, queue: queue) { [weak self] in
                self?.updateProcesses()
            },
        ].compactMap { $0 }
    }

    func reattach(reason: Phrase, attempt: CaptureRecovery.Attempt) {
        cutReason = cutReason ?? reason
        tearDown()
        do { try setUp() } catch { retry(reason: reason, after: error) }
    }
}
