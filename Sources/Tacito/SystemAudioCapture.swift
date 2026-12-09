import AVFoundation
import CoreAudio
import Foundation
import TacitoCore
import TacitoSystem

final class SystemAudioCapture: @unchecked Sendable {
    enum Mode {
        case processes(bundles: [String])
        case global
    }

    let track: WAVTrack
    let mode: Mode
    var setup: TapAggregate?
    var ioProc: AudioDeviceIOProcID?
    var listeners: [CA.Listener] = []
    var setupListeners: [CA.Listener] = []
    let queue = DispatchQueue(label: "tacito.system-audio")
    var stopped = false
    var retries = 0
    var generation = 0
    var reattachPending = false
    var lastStart = 0.0
    var throttle = RestartThrottle(limit: 3, pause: 20)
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
                self.stopped = true
                self.generation += 1
                for listener in self.listeners { listener.remove() }
                self.listeners = []
                self.tearDown()
                continuation.resume()
            }
        }
    }

    func watch() {
        queue.async { [weak self] in
            guard let self, !self.stopped, !self.reattachPending, let setup = self.setup else { return }
            if Clock.now - max(self.track.lastBlock, self.lastStart) > 5 {
                self.schedule(reason: L10n.phrase("5 s without tap blocks"))
                return
            }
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

    func schedule(reason: Phrase, delay: Double = 0.3) {
        guard !stopped else { return }
        let now = Clock.now
        let wait = throttle.wait(for: delay, now: now)
        if wait > delay {
            Log.write(
                "system: \(throttle.recent(now: now)) restarts in the last minute; waiting \(Int(wait)) s before rebuilding (\(reason.english))"
            )
        }
        generation += 1
        let scheduled = generation
        reattachPending = true
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, scheduled == self.generation else { return }
            self.reattach(reason: reason)
        }
    }

    private func reattach(reason: Phrase) {
        guard !stopped else { return }
        throttle.restarted(at: Clock.now)
        Log.write("system: rebuilding tap and aggregate (\(reason.english))")
        tearDown()
        do {
            try setUp()
            onWarning?(L10n.phrase("Meeting audio re-hooked (%@)", reason.argument))
        } catch {
            retries += 1
            let delay = retryDelay(retries, cap: 8)
            Log.write("system: retry \(retries) in \(delay) s (\(PhraseArgument.english(of: error)))")
            schedule(reason: reason, delay: delay)
        }
    }
}
