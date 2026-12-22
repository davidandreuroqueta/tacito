import AVFoundation
import CoreAudio
import Foundation
import TacitoCore
import TacitoSystem

final class MicrophoneCapture: RecoveringCapture, @unchecked Sendable {
    let logName = "mic"
    let track: WAVTrack
    var capture: MicrophoneSession?
    var device: AudioDeviceID?
    var meetingDevice: AudioDeviceID?
    var rejected: AudioDeviceID?
    var defaultListener: CA.Listener?
    var aliveListener: CA.Listener?
    var errorObserver: NSObjectProtocol?
    let queue = DispatchQueue(label: "tacito.mic")
    var recovery = CaptureRecovery(
        silence: 3, longestRetry: 30, throttle: RestartThrottle(limit: 4, pause: 15))
    var debouncer = Debouncer()
    var reattachQuietly = false
    var unannounced: Phrase?
    var history: [String] = []
    var onWarning: ((Phrase) -> Void)?

    init(track: WAVTrack) { self.track = track }

    func start(preferred: AudioDeviceID?) async -> Phrase? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.begin(preferred: preferred)) }
        }
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.end()
                continuation.resume()
            }
        }
    }

    func follow(useMeetingMicrophone updated: AudioDeviceID?) {
        queue.async { [weak self] in
            guard let self, !self.recovery.isOver, let updated, updated != self.meetingDevice, updated != self.rejected,
                CA.hasInput(updated), CA.transport(updated) != .aggregate
            else { return }
            self.meetingDevice = updated
            if updated != self.device {
                self.schedule(reason: L10n.phrase("the meeting now uses %@", CA.describe(updated)))
            }
        }
    }

    func watch() {
        queue.async { [weak self] in
            guard let self else { return }
            switch self.currentHealth() {
            case .steady: break
            case .stalled: self.schedule(reason: L10n.phrase("3 s without microphone audio"))
            case .missing(let seconds): self.reportMissing(for: seconds)
            case .hearing(let missing): self.reportHearing(missingFor: missing)
            }
        }
    }

    private func begin(preferred: AudioDeviceID?) -> Phrase? {
        meetingDevice = preferred
        defaultListener = CA.Listener(CA.system, kAudioHardwarePropertyDefaultInputDevice, queue: queue) {
            [weak self] in
            guard let self, self.meetingDevice == nil else { return }
            self.schedule(reason: L10n.phrase("default input changed"))
        }
        do {
            try startSession(variant: 0)
            return nil
        } catch {
            retry(reason: L10n.phrase("the microphone did not start"), after: error)
            return PhraseArgument(error).phrase
        }
    }

    private func end() {
        recovery.end()
        defaultListener?.remove()
        defaultListener = nil
        aliveListener?.remove()
        aliveListener = nil
        tearDown()
    }

    private func reportMissing(for seconds: Int) {
        onWarning?(
            L10n.phrase(
                "Still no microphone after %lld s; your voice is not being recorded. Retrying on its own (at most every 30 s)",
                seconds))
    }

    private func reportHearing(missingFor missing: Int?) {
        let name = device.map(CA.describe) ?? "?"
        if let missing {
            onWarning?(L10n.phrase("Microphone recovered after %lld s without it: %@", missing, name))
        } else if let unannounced {
            onWarning?(L10n.phrase("Microphone re-hooked (%@): %@", unannounced.argument, name))
        }
        unannounced = nil
    }

    func reattach(reason: Phrase, attempt: CaptureRecovery.Attempt) {
        let previous = device
        let wasQuiet = reattachQuietly
        reattachQuietly = false
        if recovery.retries > 3, let meetingDevice { rejected = meetingDevice }
        tearDown()
        do {
            try startSession(variant: recovery.retries % 3)
            if !wasQuiet || device != previous { unannounced = unannounced ?? reason }
        } catch {
            retry(reason: reason, after: error)
        }
    }
}
