import Foundation
import TacitoCore
import TacitoSystem

extension RecordingCoordinator {
    func finishStopping(reason: StopReason, title: String, discard: Bool) async {
        guard let outcome = await context.recorder.stop() else { return }
        let notebook = context.notebook
        let inNotebook = notebook.folder == outcome.folder
        if inNotebook { notebook.notesStore?.saveNow() }
        if discard || outcome.duration < context.config.minSeconds {
            let keptAsNote = await reset(outcome.folder, duration: outcome.duration)
            if inNotebook { notebook.recordingFinished(remainsAsNote: keptAsNote) }
            let extra = keptAsNote ? L10n.text(" Your notes are kept.") : ""
            context.prompts.notify(
                discard ? L10n.text("Recording discarded") : L10n.text("Recording too short"),
                (discard ? title : L10n.text("Less than %lld s: not saving it.", Int(context.config.minSeconds)))
                    + extra)
        } else {
            await close(outcome)
            if inNotebook { notebook.recordingFinished() }
            let project = await context.projects.guess(outcome.folder)
            let minutes = max(1, Int((outcome.duration / 60).rounded()))
            context.prompts.notifyFinished(
                L10n.text("Recording finished: %@", title),
                L10n.text("%lld min · %@. Transcribing in the background…", minutes, reason.description),
                folder: outcome.folder.path, project: project)
            context.pipeline.enqueue(outcome.folder)
        }
        context.onChange()
    }

    func close(_ outcome: Recorder.Outcome) async {
        do {
            let folder = outcome.folder
            let recording = outcome.recording
            try await MeetingLock.inBackground { try Archive.close(folder, recording: recording) }
        } catch {
            context.fail(
                L10n.phrase("I could not close %@: %@", outcome.folder.lastPathComponent, PhraseArgument(error)))
        }
    }

    func reset(_ folder: URL, duration: Double) async -> Bool {
        do {
            return try await cleanup.reset(folder, duration: duration)
        } catch {
            context.fail(L10n.phrase("I could not close %@: %@", folder.lastPathComponent, PhraseArgument(error)))
            return true
        }
    }
}
