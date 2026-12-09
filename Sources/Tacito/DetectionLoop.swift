import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class DetectionLoop {
    private let context: AppContext
    private let observer: MeetingObserver
    private let recording: RecordingCoordinator
    private let background: BackgroundLive
    private let agenda: AgendaWriter
    private var timer: Timer?
    var onTick: () -> Void = {}

    init(
        context: AppContext, observer: MeetingObserver, recording: RecordingCoordinator, background: BackgroundLive,
        agenda: AgendaWriter
    ) {
        self.context = context
        self.observer = observer
        self.recording = recording
        self.background = background
        self.agenda = agenda
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        if let until = context.pausedUntil, until < Date() { context.pausedUntil = nil }
        let observation = observer.observe()
        let phase = context.machine.phase
        if context.pausedUntil == nil || phase == .recording || phase == .asking {
            for action in context.machine.tick(observation) { recording.perform(action) }
        }
        updateCountdown(now: observation.now)
        let recorder = context.recorder
        if recorder.recording { followRecording(recorder) }
        let active = recorder.recording && !recording.stopping && !recording.starting
        background.check(recordingFolder: active ? recorder.folder : nil)
        agenda.write(force: false)
        onTick()
    }

    private func followRecording(_ recorder: Recorder) {
        if context.machine.phase != .recording && !recording.starting && !recording.stopping {
            recording.stop(reason: .meetingEnded)
        } else {
            recorder.check(useMeetingMicrophone: observer.microphoneOf(app: context.machine.app))
        }
        if context.notebook.folder == recorder.folder { context.notebook.update(seconds: recorder.seconds) }
    }

    private func updateCountdown(now: Date) {
        let remaining = context.machine.secondsUntilStop(now: now)
        let app = context.machine.app ?? "?"
        if (remaining != nil) != (context.countdown != nil), context.recorder.recording {
            if let remaining {
                Log.write(
                    "end: \(app) released the mic; stopping in \(Int(remaining.rounded())) s if it does not return")
            } else if context.machine.phase == .recording {
                Log.write("end: \(app) has the mic again; still recording")
            }
        }
        context.countdown = remaining
    }
}
