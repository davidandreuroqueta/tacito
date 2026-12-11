import AppKit
import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class Workspace {
    private let context: AppContext
    private let main: MainModel
    private lazy var summary = PanelController(model: main.meeting.panel)
    private var nextMessage = 0
    private var conversation = 0

    var editNotes: (URL) -> Void = { _ in }
    var openVoices: (URL, String) -> Void = { _, _ in }

    init(context: AppContext, main: MainModel) {
        self.context = context
        self.main = main
        bindDetail()
        bindAssistant()
        bindDictionary()
    }

    private var detail: MeetingDetailModel { main.meeting }

    func open(_ path: String) {
        let folder = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: MeetingFiles.url(MeetingFiles.meta, in: folder).path) else {
            NSWorkspace.shared.open(folder)
            return
        }
        Log.write("workspace: opening \(folder.lastPathComponent)")
        main.section = .meetings
        main.opened = path
        load(folder, fresh: detail.header?.folder != path)
    }

    func reloadOpened() {
        guard let path = main.opened else { return }
        load(URL(fileURLWithPath: path), fresh: false)
    }

    private func load(_ folder: URL, fresh: Bool) {
        let meta = Archive.read(folder)
        let event = meta["event"] as? [String: Any]
        let participants =
            (meta["participants"] as? [String]) ?? (event?["participants"] as? [String]) ?? []
        let start = (meta["start"] as? String).flatMap { Archive.iso.date(from: $0) } ?? Archive.start(folder)
        let header = MeetingHeader(
            folder: folder.path,
            title: (meta["title"] as? String) ?? folder.lastPathComponent,
            start: start,
            durationMin: (meta["duration_s"] as? Double).map { Int(($0 / 60).rounded()) }
                ?? (meta["duration_s"] as? Int).map { Int((Double($0) / 60).rounded()) },
            app: meta["app"] as? String, participants: participants,
            hasVoices: FileManager.default.fileExists(atPath: MeetingFiles.url(Voices.fileName, in: folder).path),
            state: meta["state"] as? String)
        if header != detail.header { detail.header = header }
        let notes = (try? String(contentsOf: MeetingFiles.url(Notes.markdownFile, in: folder), encoding: .utf8)) ?? ""
        if notes != detail.notes { detail.notes = notes }
        let turns =
            (try? Data(contentsOf: MeetingFiles.url(MeetingTranscript.fileName, in: folder))).map {
                MeetingTranscript.read($0, me: context.config.me)
            } ?? []
        if turns != detail.turns { detail.turns = turns }
        summary.commands = context.commands
        summary.me = context.config.me
        summary.load(folder, fresh: fresh || summary.folder != folder)
        let markdown =
            (try? String(contentsOf: MeetingFiles.url(MeetingFiles.summaryMarkdown, in: folder), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        detail.panel.summary = (markdown?.isEmpty ?? true) ? nil : markdown
        detail.panel.hasTranscript = !turns.isEmpty
        detail.panel.state = .finished
        if fresh {
            detail.transcriptQuery = ""
            detail.tab = detail.hasSummary ? .summary : (notes.isEmpty && !turns.isEmpty ? .transcript : .notes)
        }
    }

    private func bindDetail() {
        detail.onEditNotes = { [weak self] in
            guard let path = self?.main.opened else { return }
            self?.editNotes(URL(fileURLWithPath: path))
        }
        detail.onOpenFolder = { [weak self] in
            guard let path = self?.main.opened else { return }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
        detail.onOpenVoices = { [weak self] in
            guard let self, let header = self.detail.header else { return }
            self.openVoices(URL(fileURLWithPath: header.folder), header.title)
        }
        detail.onPlay = { [weak self] turn in
            guard let self else { return }
            let key = "turn-\(turn.start)"
            if self.detail.panel.playing == key {
                self.detail.panel.onStopPlayback()
            } else {
                self.detail.panel.onPlayAt(turn.start, key)
            }
        }
        detail.panel.onOpenFolder = detail.onOpenFolder
        detail.panel.onOpenTranscript = { [weak self] in self?.detail.tab = .transcript }
    }

    private func bindAssistant() {
        let assistant = main.assistant
        assistant.onSend = { [weak self] question in self?.ask(question) }
        assistant.onOpenSource = { [weak self] source in self?.open(source.folder) }
        assistant.onNewChat = { [weak self] in
            guard let self else { return }
            self.conversation += 1
            assistant.messages = []
            assistant.thinking = false
        }
    }

    private func ask(_ question: String) {
        let assistant = main.assistant
        let history = assistant.messages
        append(.user, question)
        assistant.thinking = true
        let folder = assistant.scoped && main.section == .meetings ? main.opened : nil
        let current = conversation
        Log.write("assistant: asking" + (folder == nil ? " about all meetings" : " about one meeting"))
        context.commands.decoded(
            AskResponse.self, "ask", Assistant.arguments(question: question, folder: folder, history: history),
            queue: .ask, timeout: Assistant.budget
        ) { [weak self] result in
            guard let self, self.conversation == current else { return }
            assistant.thinking = false
            switch result {
            case .success(let response): self.append(.assistant, response.answer, response.sources)
            case .failure(let failure):
                self.append(.failure, L10n.text("I could not answer: %@", failure.message))
            }
        }
    }

    private func append(_ role: ChatMessage.Role, _ text: String, _ sources: [AskSource] = []) {
        nextMessage += 1
        main.assistant.messages.append(ChatMessage(id: nextMessage, role: role, text: text, sources: sources))
    }

    private func bindDictionary() {
        let dictionary = main.dictionary
        dictionary.onLoad = { [weak self] in self?.glossary(Assistant.glossaryList) }
        dictionary.onAdd = { [weak self] term in self?.glossary(Assistant.glossaryArguments(add: term)) }
        dictionary.onRemove = { [weak self] term in self?.glossary(Assistant.glossaryArguments(remove: term)) }
    }

    private func glossary(_ arguments: [String]) {
        let dictionary = main.dictionary
        dictionary.busy = true
        context.commands.decoded(
            GlossaryResponse.self, "glossary", arguments, queue: .read, timeout: PipelineBudget.plugins
        ) { result in
            dictionary.busy = false
            dictionary.loaded = true
            switch result {
            case .success(let response):
                dictionary.terms = response.terms
                dictionary.base = response.base
                dictionary.error = ""
            case .failure(let failure):
                dictionary.error = L10n.text("I could not update the dictionary: %@", failure.message)
            }
        }
    }

    func refreshUpcoming() {
        let config = context.config
        guard config.useCalendar, context.calendar.allowed else {
            if !main.upcoming.isEmpty { main.upcoming = [] }
            return
        }
        let now = Date()
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let events =
            (context.calendar.dayEvents(now, ignored: config.ignoredCalendars)
            + context.calendar.dayEvents(tomorrow, ignored: config.ignoredCalendars))
            .filter { $0.end > now }
            .sorted { $0.start < $1.start }
        let upcoming = Array(events.prefix(8))
        if upcoming != main.upcoming { main.upcoming = upcoming }
    }

    func copyRecordingNotice() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            L10n.text(
                "Heads-up: I am recording this meeting with Tácito to take notes. The recording and the transcript stay on my Mac."
            ), forType: .string)
        Log.write("recording notice copied")
    }
}
