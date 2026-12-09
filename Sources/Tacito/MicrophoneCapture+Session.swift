import AVFoundation
import CoreAudio
import Foundation
import TacitoCore
import TacitoSystem

extension MicrophoneCapture {
    func pickDevice(variant: Int) throws -> (AVCaptureDevice, AudioDeviceID?) {
        var requested = MicrophoneSession.choose(meeting: meetingDevice, rejected: rejected)
        if variant == 2, let builtIn = MicrophoneSession.builtInMicrophone() { requested = builtIn }
        if let device = MicrophoneSession.captureDevice(for: requested) { return (device, requested) }
        guard let builtIn = MicrophoneSession.builtInMicrophone(),
            let device = MicrophoneSession.captureDevice(for: builtIn)
        else {
            throw CA.error(-1, L10n.phrase("I cannot find the microphone in AVCapture"))
        }
        if let requested {
            Log.write("mic: AVCapture does not see \(CA.describe(requested)); using the built-in one")
            if requested == meetingDevice { rejected = requested }
        }
        return (device, builtIn)
    }

    func startSession(variant: Int) throws {
        let (captureDevice, chosen) = try pickDevice(variant: variant)
        let opened = try MicrophoneSession.open(captureDevice, into: track)
        capture = opened
        device = chosen
        lastStart = Clock.now
        observeErrors(of: opened.session)
        watchDevice(variant: variant)
        if let since = missingSince, warnedNoMicrophone {
            onWarning?(
                L10n.phrase(
                    "Microphone recovered after %lld s without it: %@", Int(Clock.now - since),
                    device.map(CA.describe) ?? "?"))
        }
        missingSince = nil
        warnedNoMicrophone = false
        retries = 0
        reattachPending = false
    }

    func observeErrors(of session: AVCaptureSession) {
        let observed = ObjectIdentifier(session)
        errorObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureSessionRuntimeError, object: session, queue: nil
        ) { [weak self] notification in
            let reason =
                (notification.userInfo?[AVCaptureSessionErrorKey] as? NSError).map(PhraseArgument.init)
                ?? Phrase.unknown.argument
            guard let microphone = self else { return }
            microphone.queue.async {
                guard let current = microphone.capture?.session, ObjectIdentifier(current) == observed else { return }
                let burst = microphone.debouncer.trigger(now: Clock.now)
                microphone.schedule(
                    reason: L10n.phrase("microphone session error (%@)", reason), delay: burst.delay,
                    quietly: microphone.debouncer.recent > microphone.debouncer.free)
            }
        }
    }

    func watchDevice(variant: Int) {
        aliveListener?.remove()
        aliveListener = nil
        guard let device else { return }
        aliveListener = CA.Listener(device, kAudioDevicePropertyDeviceIsAlive, queue: queue) { [weak self] in
            guard let self, !CA.isAlive(device) else { return }
            self.schedule(reason: L10n.phrase("%@ disconnected", CA.name(device)))
        }
        let description = CA.describe(device)
        if history.last != description { history.append(description) }
        Log.write("mic: recording from \(description) (AVCapture)" + (variant > 0 ? " (variant \(variant))" : ""))
    }

    func tearDown() {
        if let observer = errorObserver {
            NotificationCenter.default.removeObserver(observer)
            errorObserver = nil
        }
        capture?.close()
        if capture != nil, missingSince == nil { missingSince = Clock.now }
        capture = nil
    }
}
