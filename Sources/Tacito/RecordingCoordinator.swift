import CoreAudio
import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class RecordingCoordinator {
    let context: AppContext
    let cleanup: RecordingCleanup
    private let observer: MeetingObserver
    private var flow = RecordingFlow()
    var currentTitle = ""
    var question = EventQuestion()
    private var startTask: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?

    init(context: AppContext, observer: MeetingObserver, cleanup: RecordingCleanup) {
        self.context = context
        self.observer = observer
        self.cleanup = cleanup
    }

    var starting: Bool { flow.starting }
    var stopping: Bool { flow.stopping }
    var busy: Bool { flow.busy(recorderActive: context.recorder.recording) }
    var canRecord: Bool { !context.recorder.recording && !flow.starting }

    func perform(_ action: DetectionAction) {
        switch action {
        case .ask(let app): ask(app: app)
        case .withdrawPrompt:
            context.prompts.removeQuestion(reason: "the call ended unanswered")
            question = EventQuestion()
            flow.withdrawPending()
        case .stop(let reason):
            if reason == .meetingChanged { Log.write("meeting change: \(context.machine.lastChange ?? "?")") }
            stop(reason: reason)
        }
    }

    func ignore() {
        context.machine.ignore()
        question = EventQuestion()
        Log.write("ignored: \(context.machine.app ?? "?")")
        context.onChange()
    }

    func record(app: String?, withScreen: Bool? = nil, source: String = "menu") {
        let request = RecordRequest(app: app, withScreen: withScreen, source: source)
        switch flow.record(request, recorderActive: context.recorder.recording) {
        case .refuse: return
        case .afterStop:
            context.prompts.removeQuestion()
            Log.write("record: waiting for the previous recording to finish closing")
        case .begin: begin(request)
        }
    }

    func stop(reason: StopReason, discard: Bool = false) {
        guard flow.stop(recorderActive: context.recorder.recording) else { return }
        context.live.cancelBackground()
        Log.write("stop: \(reason.rawValue)")
        let title = currentTitle
        let start = startTask
        stopTask = Task { @MainActor in
            await start?.value
            await finishStopping(reason: reason, title: title, discard: discard)
            stopTask = nil
            if let pending = flow.stopFinished() {
                record(app: pending.app, withScreen: pending.withScreen, source: pending.source)
            }
        }
    }

    func stopByHand(discard: Bool) {
        context.machine.stopManually(meetingContinues: !observer.observe().withMic.isEmpty)
        stop(reason: discard ? .discarded : .byHand, discard: discard)
    }

    func closeForTermination() async {
        flow.terminate()
        context.live.cancelBackground()
        await startTask?.value
        await stopTask?.value
        guard let outcome = await context.recorder.stop() else { return }
        await close(outcome)
    }

    private func begin(_ request: RecordRequest) {
        context.prompts.removeQuestion()
        AudioClipPlayer.stopAll()
        let app = request.app
        let (event, dismissed) = takeQuestionEvent(app: app)
        let title = event?.title ?? EventChoice.untitled(app: app, start: Date(), time: Self.time)
        let folder: URL
        do {
            folder = try Archive.create(
                base: context.config.expandedMeetingsDir, title: title, app: app, event: event?.json)
        } catch {
            flow.startFinished()
            context.fail(L10n.phrase("I could not create the folder: %@", PhraseArgument(error)))
            return
        }
        Log.write("record: app=\(app ?? "manual") (from \(request.source)) → \(folder.lastPathComponent)")
        start(
            in: folder, title: title, app: app, event: event, dismissed: dismissed,
            withScreen: request.withScreen ?? Preferences.withScreen)
    }

    private func start(
        in folder: URL, title: String, app: String?, event: MeetingCalendar.Event?, dismissed: Set<String>,
        withScreen: Bool
    ) {
        currentTitle = title
        context.lastIncident = ""
        context.machine.startRecording(now: Date(), app: app, event: event?.reference, dismissed: dismissed)
        if let event { BriefLauncher(context: context).launch(for: event, folder: folder) }
        let microphone = observer.microphoneOf(app: app)
        Log.write(
            "record: mic=\(microphone.map(CA.describe) ?? "default")" + (withScreen ? " + screen" : " · audio only"))
        let start = Archive.start(folder) ?? Date()
        let notebook = context.notebook
        if !notebook.switchTo(recordingFolder: folder, title: title, start: start), Preferences.openNotes {
            notebook.open(folder: folder, title: title, start: start, recording: true, loose: false)
        }
        let bundles = app.flatMap { name in context.config.apps.first { $0.name == name } }?.bundles ?? []
        startTask = Task { @MainActor in
            await startRecorder(in: folder, bundles: bundles, microphone: microphone, withScreen: withScreen)
            flow.startFinished()
            startTask = nil
            context.onChange()
        }
    }

    private func startRecorder(in folder: URL, bundles: [String], microphone: AudioDeviceID?, withScreen: Bool) async {
        do {
            try await context.recorder.record(
                in: folder, bundles: bundles, global: context.config.systemAudio == .global, microphone: microphone,
                withScreen: withScreen)
        } catch {
            context.machine.stopManually(meetingContinues: true)
            let keptAsNote = await reset(folder, duration: 0)
            if context.notebook.folder == folder { context.notebook.recordingFinished(remainsAsNote: keptAsNote) }
            context.fail(
                L10n.phrase("I could not record: %@", PhraseArgument(error))
                    + (keptAsNote ? L10n.phrase(" Your notes are kept.") : Phrase(verbatim: "")))
        }
    }
}
