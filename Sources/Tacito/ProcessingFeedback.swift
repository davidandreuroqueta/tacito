import Foundation
import TacitoCore
import TacitoSystem

@MainActor
struct ProcessingFeedback {
    let context: AppContext
    let notesChanged: (URL) -> Void

    func finished(_ folder: URL, _ result: Result<ProcessOutput, CommandFailure>) {
        let meta = Archive.read(folder)
        let title = meta["title"] as? String ?? folder.lastPathComponent
        let state = (meta["state"] as? String).flatMap(MeetingMeta.State.init)
        switch result {
        case .success where state?.isProcessed == true:
            announceTranscript(folder, title: title)
        case .success(let output):
            reportFailure(
                title, (meta["error"] as? String).map { Phrase(verbatim: $0) } ?? L10n.phrase("code %d", output.code))
        case .failure(let failure):
            reportFailure(title, Phrase(text: failure.message, english: failure.english))
        }
        if FileManager.default.fileExists(atPath: MeetingFiles.url(Notes.markdownFile, in: folder).path) {
            if let store = context.notebook.notesStore, store.folder == folder { store.saveNow() }
            notesChanged(folder)
        }
        if context.notebook.folder == folder { context.notebook.refresh() }
        context.refreshRecent()
        context.onChange()
    }

    private func announceTranscript(_ folder: URL, title: String) {
        let voices =
            (try? Data(contentsOf: MeetingFiles.url(Voices.fileName, in: folder))).flatMap(Voices.read)?.voices ?? []
        let unnamed = Voices.unnamedCount(voices)
        let extra =
            unnamed == 0
            ? "" : " " + L10n.text("%lld unnamed voices: name them in Tácito › Recent meetings › Voices.", unnamed)
        context.prompts.notify(
            L10n.text("Transcript ready: %@", title), L10n.text("Tap to open it.") + extra,
            open: folder.appendingPathComponent(MeetingFiles.transcriptMarkdown).path)
    }

    private func reportFailure(_ title: String, _ reason: Phrase) {
        context.fail(
            L10n.phrase(
                "I could not transcribe “%@”: %@. The audio is kept; check pipeline.log.", title, reason.argument))
    }
}
