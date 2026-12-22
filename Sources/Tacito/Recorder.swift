import CoreAudio
import CoreGraphics
import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class Recorder {
    struct Outcome {
        let folder: URL
        let duration: Double
        let microphoneDevices: [String]
        let systemSources: [String]
        let incidents: [String]
        let insertedSilence: [String: Double]
        let screen: [String: Any]?

        var recording: MeetingMeta.Recording {
            MeetingMeta.Recording(
                duration: duration, microphoneDevices: microphoneDevices, systemSources: systemSources,
                incidents: incidents, insertedSilence: insertedSilence, screen: screen, hasNotes: false)
        }
    }

    private(set) var folder: URL?
    private var origin: Double?
    private var microphone: MicrophoneCapture?
    private var system: SystemAudioCapture?
    private var fallbackAudio: SCKCapture?
    private var meTrack: WAVTrack?
    private var othersTrack: WAVTrack?
    private var screen: ScreenCapture?
    private(set) var incidents: [String] = []
    var onWarning: ((String) -> Void)?

    var recording: Bool { folder != nil }
    var seconds: Double { origin.map { Clock.now - $0 } ?? 0 }
    var peaks: (me: Float, others: Float) { (meTrack?.peak ?? 0, othersTrack?.peak ?? 0) }

    func record(
        in folder: URL, bundles: [String], global: Bool, microphone preferredMicrophone: AudioDeviceID?,
        withScreen: Bool = false
    ) async throws {
        let origin = Clock.now
        incidents = []
        let me = try WAVTrack(
            url: folder.appendingPathComponent(MeetingFiles.wav(track: "me")), name: "me", origin: origin)
        let others = try WAVTrack(
            url: folder.appendingPathComponent(MeetingFiles.wav(track: "others")), name: "others", origin: origin)
        others.watchSampleRate = true
        for track in [me, others] { track.onWarning = { [weak self] text in self?.noteIncident(text) } }
        meTrack = me
        othersTrack = others
        self.folder = folder
        self.origin = origin
        let microphoneStarted = await startMicrophone(me, preferred: preferredMicrophone)
        let mode: SystemAudioCapture.Mode = (global || bundles.isEmpty) ? .global : .processes(bundles: bundles)
        await startMeetingAudio(others, mode: mode, bundles: bundles)
        guard microphoneStarted || system != nil || fallbackAudio != nil else {
            await microphone?.stop()
            microphone = nil
            _ = me.close(endTime: Clock.now)
            _ = others.close(endTime: Clock.now)
            reset()
            throw CA.error(-20, L10n.phrase("could not record either the microphone or the meeting audio"))
        }
        if withScreen { await recordScreen(in: folder, bundles: bundles, origin: origin) }
    }

    private func startMicrophone(_ track: WAVTrack, preferred: AudioDeviceID?) async -> Bool {
        let capture = MicrophoneCapture(track: track)
        capture.onWarning = { [weak self] text in self?.noteIncident(text) }
        microphone = capture
        guard let failure = await capture.start(preferred: preferred) else { return true }
        noteIncident(L10n.phrase("The microphone does not start (%@); retrying", failure.argument))
        return false
    }

    private func startMeetingAudio(_ track: WAVTrack, mode: SystemAudioCapture.Mode, bundles: [String]) async {
        let tapFailure: Error
        do {
            system = try await startTap(track, mode: mode)
            return
        } catch {
            tapFailure = error
            Log.write("tap: \(PhraseArgument.english(of: error))")
        }
        if case .processes = mode, let global = try? await startTap(track, mode: .global) {
            system = global
            noteIncident(
                L10n.phrase("The app tap failed (%@); recording all the system audio", PhraseArgument(tapFailure)))
            return
        }
        let fallback = SCKCapture(track: track, bundles: bundles)
        fallback.onWarning = { [weak self] text in self?.noteIncident(text) }
        do {
            try await fallback.start()
            fallbackAudio = fallback
            noteIncident(L10n.phrase("Meeting audio through ScreenCaptureKit (plan B)"))
        } catch {
            noteIncident(
                L10n.phrase(
                    "No meeting audio: tap (%@) and ScreenCaptureKit (%@) failed. Recording only the microphone.",
                    PhraseArgument(tapFailure), PhraseArgument(error)))
        }
    }

    private func startTap(_ track: WAVTrack, mode: SystemAudioCapture.Mode) async throws -> SystemAudioCapture {
        let capture = SystemAudioCapture(track: track, mode: mode)
        capture.onWarning = { [weak self] text in self?.noteIncident(text) }
        try await capture.start()
        return capture
    }

    private func recordScreen(in folder: URL, bundles: [String], origin: Double) async {
        guard CGPreflightScreenCaptureAccess() else {
            noteIncident(
                L10n.phrase(
                    "No video: the screen recording permission is missing (Settings › Privacy › Screen Recording). Recording only audio."
                ))
            return
        }
        let capture = ScreenCapture(url: folder.appendingPathComponent(MeetingFiles.screenVideo), origin: origin)
        capture.onWarning = { [weak self] text in self?.noteIncident(text) }
        do {
            try await capture.start(bundles: bundles)
            guard self.folder == folder else {
                _ = await capture.stop()
                try? FileManager.default.removeItem(at: capture.url)
                return
            }
            screen = capture
        } catch { noteIncident(L10n.phrase("No screen video (%@). Recording only audio.", PhraseArgument(error))) }
    }

    var recordsScreen: Bool { screen != nil }

    func check(useMeetingMicrophone: AudioDeviceID?) {
        microphone?.follow(useMeetingMicrophone: useMeetingMicrophone)
        microphone?.watch()
        system?.watch()
        fallbackAudio?.watch()
    }

    func stop() async -> Outcome? {
        guard let folder else { return nil }
        await microphone?.stop()
        await system?.stop()
        await fallbackAudio?.stop()
        let video = await screen?.stop()
        let endTime = Clock.now
        let meDuration = meTrack?.close(endTime: endTime) ?? 0
        let othersDuration = othersTrack?.close(endTime: endTime) ?? 0
        let outcome = Outcome(
            folder: folder,
            duration: RecordingSummary.duration(tracks: [meDuration, othersDuration], elapsed: seconds),
            microphoneDevices: microphone?.history ?? [],
            systemSources: RecordingSummary.meetingAudio(
                tap: system?.history ?? [], screenCaptureKit: fallbackAudio != nil),
            incidents: incidents,
            insertedSilence: ["me": meTrack?.insertedSilences ?? 0, "others": othersTrack?.insertedSilences ?? 0],
            screen: video)
        reset()
        return outcome
    }

    private func reset() {
        microphone = nil
        system = nil
        fallbackAudio = nil
        screen = nil
        meTrack = nil
        othersTrack = nil
        folder = nil
        origin = nil
    }

    nonisolated private func noteIncident(_ incident: Phrase) {
        Log.write("recording: " + incident.english)
        DispatchQueue.main.async { [weak self] in self?.appendIncident(incident.text) }
    }

    private func appendIncident(_ text: String) {
        incidents.append(RecordingSummary.incident(text, elapsed: seconds))
        onWarning?(text)
    }
}
