import Foundation
import TacitoCore
import TacitoSystem

@MainActor
struct RecordingCleanup {
    let notebook: Notebook
    let notesChanged: (URL) -> Void

    func reset(_ folder: URL, duration: Double) async throws -> DiscardedRecording {
        let files = FileManager.default
        let present = Set((try? files.contentsOfDirectory(atPath: folder.path)) ?? [])
        let hasNotes = hasNotes(folder)
        switch Notes.cleanup(files: present, hasNotes: hasNotes) {
        case .deleteFolder:
            if notebook.folder == folder { notebook.close() }
            try? files.removeItem(at: folder)
            return .deleted
        case .removeMedia(let media):
            for name in media { try? files.removeItem(at: folder.appendingPathComponent(name)) }
            try await MeetingLock.inBackground { try Archive.convertToNote(folder, duration: duration) }
            Log.write(
                "recording not saved: \(folder.lastPathComponent) stays as a note, with "
                    + (hasNotes ? "notes" : "files that are not mine"))
            notesChanged(folder)
            return hasNotes ? .keptNotes : .keptOtherFiles
        }
    }

    private func hasNotes(_ folder: URL) -> Bool {
        if notebook.folder == folder { return notebook.hasContent }
        return NotesStore(folder: folder, start: Date()).hasContent
    }
}
