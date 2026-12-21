import AppKit
import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class NotesCoordinator {
    private let context: AppContext
    var currentTitle: () -> String = { "" }

    init(context: AppContext) { self.context = context }

    private var notebook: Notebook { context.notebook }

    func toggle() {
        if notebook.visible {
            notebook.hide()
        } else {
            show()
        }
    }

    func show() {
        let recorder = context.recorder
        if recorder.recording, let folder = recorder.folder, notebook.folder != folder {
            notebook.open(
                folder: folder, title: currentTitle(), start: Archive.start(folder) ?? Date(), recording: true,
                loose: false)
        } else if notebook.folder != nil {
            notebook.show()
        } else {
            newNote()
        }
        context.onChange()
    }

    func newNote() {
        let event = context.currentEvent()
        let title = event?.title ?? L10n.text("Note %@", Date().formatted(date: .omitted, time: .shortened))
        do {
            let folder = try Archive.create(
                base: context.config.expandedMeetingsDir, title: title, app: nil, event: event?.json, kind: .notes)
            Log.write("new note → \(folder.lastPathComponent)")
            notebook.open(
                folder: folder, title: title, start: Archive.start(folder) ?? Date(), recording: false, loose: true)
        } catch {
            context.fail(L10n.phrase("I could not create the note: %@", PhraseArgument(error)))
        }
        context.onChange()
    }

    func notesChanged(_ folder: URL) {
        guard context.recorder.folder != folder, !context.pipeline.contains(folder) else { return }
        context.commands.reindex("notes", ["notes", folder.path], timeout: PipelineBudget.notes) { [weak self] done in
            self?.report(done)
            self?.context.refreshRecent()
        }
    }

    func deleteEmptyNote(_ folder: URL) {
        guard Archive.read(folder)["kind"] as? String == MeetingMeta.Kind.notes.rawValue, isEmptyNote(folder) else {
            return
        }
        try? FileManager.default.removeItem(at: folder)
        Log.write("empty note deleted: \(folder.lastPathComponent)")
        context.commands.reindex("index", ["index", folder.path], timeout: PipelineBudget.index) { [weak self] done in
            self?.report(done)
        }
    }

    func edit(_ folder: URL) {
        guard context.recorder.folder != folder else {
            show()
            return
        }
        let meta = Archive.read(folder)
        notebook.open(
            folder: folder, title: meta["title"] as? String ?? folder.lastPathComponent,
            start: Archive.start(folder) ?? Date(), recording: false,
            loose: meta["kind"] as? String == MeetingMeta.Kind.notes.rawValue)
    }

    func openMeeting(_ path: String) {
        let folder = URL(fileURLWithPath: path)
        let transcript = folder.appendingPathComponent(MeetingFiles.transcriptMarkdown)
        if FileManager.default.fileExists(atPath: transcript.path) {
            NSWorkspace.shared.open(transcript)
            return
        }
        guard FileManager.default.fileExists(atPath: MeetingFiles.url(Notes.markdownFile, in: folder).path),
            context.recorder.folder != folder
        else {
            NSWorkspace.shared.open(folder)
            return
        }
        let meta = Archive.read(folder)
        notebook.open(
            folder: folder, title: meta["title"] as? String ?? folder.lastPathComponent,
            start: Archive.start(folder) ?? Date(), recording: false,
            loose: meta["kind"] as? String == MeetingMeta.Kind.notes.rawValue)
    }

    private func isEmptyNote(_ folder: URL) -> Bool {
        let files = FileManager.default
        let present = Set((try? files.contentsOfDirectory(atPath: folder.path)) ?? [])
        guard Notes.cleanup(files: present, hasNotes: false) == .deleteFolder, Notes.holdsOnlyANote(files: present)
        else { return false }
        let markdown = MeetingFiles.url(Notes.markdownFile, in: folder)
        if files.fileExists(atPath: markdown.path) {
            guard let text = try? String(contentsOf: markdown, encoding: .utf8), !Notes.hasContent(text) else {
                return false
            }
        }
        let screenshots =
            (try? files.contentsOfDirectory(atPath: MeetingFiles.url(MeetingFiles.screenshots, in: folder).path)) ?? []
        guard screenshots.filter({ !$0.hasPrefix(".") }).isEmpty else {
            Log.write("note without text but with screenshots: keeping it (\(folder.lastPathComponent))")
            return false
        }
        return true
    }

    private func report(_ done: Result<Void, CommandFailure>) {
        guard case .failure(let failure) = done else { return }
        context.lastError = L10n.text("I could not reindex the notes: %@", failure.message)
        context.onChange()
    }
}
