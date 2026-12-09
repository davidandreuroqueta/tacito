import AppKit
import TacitoCore
import TacitoSystem

extension Notebook {
    func reloadLive() {
        guard let folder else { return }
        let answers =
            (try? Data(contentsOf: MeetingFiles.url(Live.answersFile, in: folder))).map(Live.readAnswers) ?? []
        if answers.count >= model.answers.count { model.answers = answers }
        let summary = (try? String(contentsOf: MeetingFiles.url(Live.summaryFile, in: folder), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        model.summary = (summary?.isEmpty ?? true) ? nil : summary
        model.hasTranscript = FileManager.default.fileExists(
            atPath: folder.appendingPathComponent(MeetingFiles.transcriptMarkdown).path)
        controller.load(folder, fresh: controller.folder != folder)
        passiveLive.load(folder, fresh: passiveLive.folder != folder, recording: recording)
    }

    func query(_ mode: LiveMode, _ question: String?) {
        guard recording, model.thinking == nil, let folder else { return }
        model.thinking = (mode, question)
        model.liveError = nil
        guard let live else { return }
        Log.write("live: asking \(mode.rawValue) in \(folder.lastPathComponent)")
        live.query(folder: folder, mode: mode, question: question) { [weak self] result in
            guard let self, self.folder == folder else { return }
            self.model.thinking = nil
            switch result {
            case .answer(let answer):
                if !self.model.answers.contains(answer) { self.model.answers.insert(answer, at: 0) }
            case .error(let message):
                self.model.liveError = .init(
                    title: question.map { L10n.text("“%@”", $0) } ?? mode.title,
                    text: L10n.text("I could not answer: %@", message))
            }
            self.paint()
        }
    }

    func insert(_ answer: LiveAnswer) -> Bool {
        insert(quote: Live.quote(answer))
    }

    func insert(quote: String) -> Bool {
        guard let store = notesStore, !store.readOnly else {
            NSSound.beep()
            return false
        }
        return editor.appendAtEnd(Live.insertion(quote: quote, after: editor.markdown()))
    }
}
