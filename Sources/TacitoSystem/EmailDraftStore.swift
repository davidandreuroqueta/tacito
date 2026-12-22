import Foundation
import TacitoCore

public final class EmailDraftStore {
    public private(set) var draft: EmailDraft?
    public private(set) var mayHoldEdits: Bool
    public var onProblem: (Phrase) -> Void = { _ in }
    private let file: URL
    private let delay: TimeInterval
    private var unsaved = false
    private var pendingSave: DispatchWorkItem?

    public init(folder: URL, delay: TimeInterval = 1) {
        file = MeetingFiles.url(After.emailFileName, in: folder)
        self.delay = delay
        draft = (try? String(contentsOf: file, encoding: .utf8)).flatMap(After.readEmail)
        mayHoldEdits = draft != nil
    }

    public func edit(_ edited: EmailDraft) {
        guard draft?.subject != edited.subject || draft?.body != edited.body else { return }
        draft = edited
        mayHoldEdits = true
        unsaved = true
        pendingSave?.cancel()
        let save = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: save)
    }

    public func replace(with written: EmailDraft) {
        draft = written
        mayHoldEdits = false
        unsaved = true
        saveNow()
    }

    public func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard unsaved, let draft else { return }
        do {
            try Data(After.emailText(draft).utf8).write(to: file, options: .atomic)
            unsaved = false
        } catch {
            Log.write("email: could not save email.md: \(PhraseArgument.english(of: error))")
            onProblem(L10n.phrase("I could not save the email draft: %@", PhraseArgument(error)))
        }
    }
}
