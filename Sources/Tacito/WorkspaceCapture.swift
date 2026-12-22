import Foundation
import TacitoCore

@MainActor
enum WorkspaceCapture {
    static func meeting(_ model: MainModel, tab: DetailTab, chat: Bool) {
        model.section = .meetings
        model.opened = "/missing/meeting/a"
        model.assistantOpen = true
        let detail = model.meeting
        detail.header = MeetingHeader(
            folder: "/missing/meeting/a", title: L10n.fixture("Acme product committee"),
            start: Date(timeIntervalSince1970: 1_796_220_000), durationMin: 58, app: "Teams",
            participants: ["Alice Martin", "Bob Chen", "Sam Taylor"], hasVoices: true,
            processing: MeetingProcessing(meta: ["state": "transcribed"]))
        detail.tab = tab
        detail.notes = Samples.notes
        detail.panel.state = .finished
        detail.panel.meetingSummary = After.read(Data(Samples.summaryJSON.utf8))
        let names = ["Alice Martin", "Bob Chen"]
        detail.turns = MeetingTranscript.turns(
            Samples.segments.enumerated().map { index, segment in
                Turn(
                    speaker: segment.isMe ? "Sam Taylor" : names[index % names.count], start: segment.start,
                    end: segment.end, text: segment.text, isMe: segment.isMe,
                    track: segment.isMe ? "me" : "others")
            })
        guard chat else { return }
        model.assistant.messages = [
            ChatMessage(id: 1, role: .user, text: L10n.fixture("What did I promise to do?")),
            ChatMessage(
                id: 2, role: .assistant,
                text: L10n.fixture(
                    "- Send Alice the final feature list before Friday.\n- Confirm with finance who pays for hosting."),
                sources: [
                    AskSource(
                        folder: "/missing/meeting/a", title: L10n.fixture("Acme product committee"),
                        date: "2026-12-02 10:00")
                ]),
        ]
    }

    static func dictionary(_ model: MainModel) {
        model.section = .dictionary
        model.dictionary.loaded = true
        model.dictionary.terms = ["Globex", "ACME-12", "Kubernetes", "Sam Taylor", "OKR", "pgvector"]
        model.dictionary.base = ["Tácito", "MCP"]
    }

    static func recent(_ today: String) -> [SearchResult] {
        [
            MainWindowCapture.meeting("a", L10n.fixture("Acme product committee"), "\(today) 10:00", 58, 4),
            MainWindowCapture.meeting("b", L10n.fixture("Acme Data daily"), "\(today) 09:00", 14, 6),
            MainWindowCapture.meeting("c", L10n.fixture("Globex: usage report"), "2026-11-27 12:00", 47, 3),
            MainWindowCapture.meeting("d", L10n.fixture("1:1 with Dan"), "2026-11-26 16:00", 31, 2),
        ]
    }

    static func home(_ model: MainModel, _ today: String) {
        model.section = .home
        model.assistantOpen = true
        model.recent = recent(today)
        let now = Date()
        model.upcoming = [
            DayEvent(
                title: L10n.fixture("Globex: usage report"), start: now.addingTimeInterval(-600),
                end: now.addingTimeInterval(1800), participants: ["Alice Martin", "Bob Chen"]),
            DayEvent(
                title: L10n.fixture("1:1 with Dan"), start: now.addingTimeInterval(5400),
                end: now.addingTimeInterval(7200), participants: ["Dan Novak"]),
        ]
    }
}
