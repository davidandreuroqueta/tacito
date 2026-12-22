import Foundation
import TacitoCore

public final class NotesStore {
    public let folder: URL
    public private(set) var start: Date
    public private(set) var marks: ParagraphMarks
    public private(set) var text: String
    public private(set) var changed = false
    public let readOnly: Bool
    public private(set) var problem: Phrase?
    public var onProblem: (Phrase?) -> Void = { _ in }
    public var recordedSeconds: () -> Double? = { nil }
    private let retryAfter: TimeInterval
    private var unsaved = false
    private var pendingSave: DispatchWorkItem?

    private var markdownURL: URL { MeetingFiles.url(Notes.markdownFile, in: folder) }
    private var jsonURL: URL { MeetingFiles.url(Notes.jsonFile, in: folder) }

    public init(folder: URL, start: Date, retryAfter: TimeInterval = 10) {
        self.folder = folder
        self.start = start
        self.retryAfter = retryAfter
        let url = MeetingFiles.url(Notes.markdownFile, in: folder)
        let exists = FileManager.default.fileExists(atPath: url.path)
        let contents = try? String(contentsOf: url, encoding: .utf8)
        readOnly = exists && contents == nil
        if readOnly {
            Log.write("notes: cannot read \(url.path): leaving it alone")
            problem = L10n.phrase("I cannot read the notes of this meeting, so I am not saving here.")
        }
        let markdown = contents ?? ""
        text = markdown
        marks = ParagraphMarks.load(
            text: markdown, json: try? Data(contentsOf: MeetingFiles.url(Notes.jsonFile, in: folder)),
            at: Date().timeIntervalSince(start))
    }

    public var hasContent: Bool { readOnly || Notes.hasContent(text) }

    public func markWarned() { changed = false }
    public var now: Double { recordedSeconds() ?? max(0, Date().timeIntervalSince(start)) }

    public func textChanged(_ updated: String) {
        guard updated != text, !readOnly else { return }
        text = updated
        marks.update(text: updated, at: now)
        changed = true
        unsaved = true
        save(after: 1)
    }

    private func save(after delay: TimeInterval) {
        pendingSave?.cancel()
        let save = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: save)
    }

    public func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard unsaved, !readOnly else { return }
        do {
            try Data(text.utf8).write(to: markdownURL, options: .atomic)
            try marks.json().write(to: jsonURL, options: .atomic)
            unsaved = false
            report(nil)
        } catch {
            Log.write("notes: could not save \(markdownURL.path): \(PhraseArgument.english(of: error))")
            report(L10n.phrase("Your notes are not being saved: %@", PhraseArgument(error)))
            save(after: retryAfter)
        }
    }

    private func report(_ found: Phrase?) {
        guard found != problem else { return }
        problem = found
        onProblem(found)
    }

    public func saveScreenshot(png: Data) -> String? {
        let directory = MeetingFiles.url(MeetingFiles.screenshots, in: folder)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let path = Notes.nextScreenshot(existing: existing, folder: directory.lastPathComponent)
        do { try png.write(to: folder.appendingPathComponent(path), options: .atomic) } catch {
            Log.write("notes: could not save the screenshot: \(PhraseArgument.english(of: error))")
            return nil
        }
        Log.write("notes: screenshot \(path) (\(png.count / 1024) KB)")
        return path
    }

    public func moveTo(_ destination: URL, start newStart: Date) -> NotesStore? {
        saveNow()
        let files = FileManager.default
        do {
            for name in [Notes.markdownFile, Notes.jsonFile, MeetingFiles.screenshots] {
                let source = MeetingFiles.url(name, in: folder)
                guard files.fileExists(atPath: source.path) else { continue }
                if files.fileExists(atPath: MeetingFiles.url(name, in: destination).path) { continue }
                try files.moveItem(at: source, to: destination.appendingPathComponent(source.lastPathComponent))
            }
        } catch {
            Log.write("notes: could not move the note to the recording: \(PhraseArgument.english(of: error))")
            return nil
        }
        var shifted = ParagraphMarks.load(text: text, json: marks.json(), at: 0)
        shifted.shift(newStart.timeIntervalSince(start))
        try? shifted.json().write(to: MeetingFiles.url(Notes.jsonFile, in: destination), options: .atomic)
        return NotesStore(folder: destination, start: newStart)
    }
}
