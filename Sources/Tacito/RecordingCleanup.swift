import Foundation
import TacitoCore
import TacitoSystem

@MainActor
struct RecordingCleanup {
    let notebook: Notebook
    let notesChanged: (URL) -> Void

    func reset(_ folder: URL, duration: Double) async throws -> Bool {
        let files = FileManager.default
        let present = Set((try? files.contentsOfDirectory(atPath: folder.path)) ?? [])
        switch Notes.cleanup(files: present, hasNotes: hasNotes(folder)) {
        case .deleteFolder:
            if notebook.folder == folder { notebook.close() }
            try? files.removeItem(at: folder)
            return false
        case .removeMedia(let media):
            for name in media { try? files.removeItem(at: folder.appendingPathComponent(name)) }
            try await MeetingLock.inBackground { try Archive.convertToNote(folder, duration: duration) }
            Log.write("recording not saved, but with notes: \(folder.lastPathComponent) stays as a note")
            notesChanged(folder)
            return true
        case .leaveAlone:
            Log.write("not deleting \(folder.lastPathComponent): it has files that are not mine")
            return false
        }
    }

    private func hasNotes(_ folder: URL) -> Bool {
        if notebook.folder == folder { return notebook.hasContent }
        let markdown = try? String(contentsOf: MeetingFiles.url(Notes.markdownFile, in: folder), encoding: .utf8)
        return Notes.hasContent(markdown ?? "")
    }
}
