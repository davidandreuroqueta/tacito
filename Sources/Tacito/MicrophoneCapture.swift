import AVFoundation
import CoreAudio
import Foundation
import TacitoCore
import TacitoSystem

final class MicrophoneCapture: @unchecked Sendable {
    let track: WAVTrack
    var capture: MicrophoneSession?
    var device: AudioDeviceID?
    var meetingDevice: AudioDeviceID?
    var rejected: AudioDeviceID?
    var defaultListener: CA.Listener?
    var aliveListener: CA.Listener?
    var errorObserver: NSObjectProtocol?
    let queue = DispatchQueue(label: "tacito.mic")
    var retries = 0
    var generation = 0
    var reattachPending = false
    var lastStart = 0.0
    var stopped = false
    var missingSince: Double?
    var warnedNoMicrophone = false
    var debouncer = Debouncer()
    var reattachQuietly = false
    var throttle = RestartThrottle(limit: 4, pause: 15)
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
            guard let self, !self.stopped, let updated, updated != self.meetingDevice, updated != self.rejected,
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
            guard let self, !self.stopped else { return }
            if self.capture == nil {
                self.watchMissingMicrophone()
            } else if !self.reattachPending, Clock.now - max(self.track.lastBlock, self.lastStart) > 3 {
                self.schedule(reason: L10n.phrase("3 s without microphone audio"))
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
            missingSince = Clock.now
            retries = 1
            Log.write("mic: does not start (\(PhraseArgument.english(of: error))); retrying in \(retryDelay(1)) s")
            schedule(reason: L10n.phrase("the microphone did not start"), delay: retryDelay(1))
            return PhraseArgument(error).phrase
        }
    }

    private func end() {
        stopped = true
        generation += 1
        defaultListener?.remove()
        defaultListener = nil
        aliveListener?.remove()
        aliveListener = nil
        tearDown()
    }

    private func watchMissingMicrophone() {
        let since = missingSince ?? Clock.now
        missingSince = since
        if Clock.now - since > 15, !warnedNoMicrophone {
            warnedNoMicrophone = true
            onWarning?(
                L10n.phrase(
                    "Still no microphone after %lld s; your voice is not being recorded. Retrying on its own (at most every 30 s)",
                    Int(Clock.now - since)))
        }
        if !reattachPending { schedule(reason: L10n.phrase("no microphone"), delay: retryDelay(max(1, retries))) }
    }

    func schedule(reason: Phrase, delay: Double = 0.3, quietly: Bool = false) {
        guard !stopped else { return }
        let wait = throttle.wait(for: delay, now: Clock.now)
        reattachQuietly = quietly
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
        Log.write("mic: re-attaching (\(reason.english))")
        let previous = device
        let wasQuiet = reattachQuietly
        tearDown()
        do {
            try startSession(variant: retries % 3)
            if !wasQuiet || device != previous {
                onWarning?(
                    L10n.phrase("Microphone re-hooked (%@): %@", reason.argument, device.map(CA.describe) ?? "?"))
            }
        } catch {
            retries += 1
            let delay = retryDelay(retries)
            Log.write("mic: retry \(retries) in \(delay) s (\(PhraseArgument.english(of: error)))")
            if retries > 3, let meeting = meetingDevice { rejected = meeting }
            schedule(reason: reason, delay: delay)
        }
    }
}
