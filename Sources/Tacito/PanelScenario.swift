import AppKit
import TacitoCore

@MainActor
struct PanelScenario {
    let name: String
    var recording = true
    var loose = false
    var notes = ""
    var answers: [String] = []
    var summary: String?
    var tab: NotesTab
    var event: (since: Double, until: Double)?
    var brief: String?
    var summaryJSON: String?
    var email: String?
    var height: CGFloat = 600
    var transcript = false
    var files: [String: String] = [:]
    var adjust: (PanelModel) -> Void = { _ in }

    static let recordedSeconds: Double = 40 * 60 + 12
}

extension PanelScenario {
    static var all: [PanelScenario] {
        [
            PanelScenario(
                name: "1-recording-live", notes: Samples.notes, answers: [Samples.minuteAnswer, Samples.summaryAnswer],
                tab: .live,
                adjust: { model in
                    if let answer = model.answers.last { model.insertedAnswers.insert(PanelModel.key(answer)) }
                }),
            PanelScenario(
                name: "2-recording-thinking", notes: Samples.notes, answers: [Samples.minuteAnswer], tab: .live,
                adjust: { model in model.thinking = (.five, nil) }),
            PanelScenario(
                name: "3-recording-error", notes: Samples.notes, answers: [Samples.minuteAnswer], tab: .live,
                adjust: { model in
                    model.liveError = .init(
                        title: LiveMode.summary.title,
                        text: L10n.text(
                            "I could not answer: %@", "The model failed: claude-code: the claude binary was not found"))
                }),
            PanelScenario(
                name: "4-recording-notes", notes: Samples.notes, answers: [Samples.summaryAnswer], tab: .notes),
            PanelScenario(
                name: "5-finished-after", recording: false, notes: Samples.notes, answers: [Samples.summaryAnswer],
                summary: Samples.summary,
                tab: .after),
            PanelScenario(
                name: "6-loose-note", recording: false, loose: true,
                notes: L10n.fixture(
                    "# Ideas for the pilot\n- Call Dan about the environment\n- [ ] Check dates with Alice"),
                tab: .notes),
            PanelScenario(
                name: "7-recording-live-empty", notes: "", tab: .live,
                adjust: { model in model.question = "" }),
            PanelScenario(
                name: "8-before-brief", notes: Samples.notes, tab: .before, event: (15, 45), brief: Samples.brief,
                height: 780),
            PanelScenario(
                name: "9-before-loading", notes: "", tab: .before, event: (1, 59), height: 600,
                adjust: { model in
                    model.briefLoading = true
                    model.brief = nil
                }),
            PanelScenario(
                name: "10-notice-two-thirds", notes: Samples.notes, tab: .before, event: (41, 19), brief: Samples.brief,
                height: 700),
            PanelScenario(
                name: "11-notice-in-notes", notes: Samples.notes, tab: .notes, event: (41, 19), brief: Samples.brief),
            PanelScenario(
                name: "12-after-summary", recording: false, notes: Samples.notes, tab: .after, event: (60, -2),
                summaryJSON: Samples.summaryJSON, height: 760,
                adjust: { model in
                    model.playing = L10n.fixture(
                        "p760.0·The export feature goes out and an offline mode comes in."
                    )
                }),
            PanelScenario(
                name: "13-after-tasks", recording: false, notes: Samples.notes, tab: .after, event: (60, -2),
                summaryJSON: Samples.summaryJSON, height: 640,
                files: [LiveTranscript.cardsFile: Samples.processedCards],
                adjust: { model in
                    model.jump = .tasks
                    model.taskActions = [TaskSendAction(plugin: "linear", hook: 0, label: "Linear")]
                    model.busyActions = ["send-linear-0-3"]
                }),
            PanelScenario(
                name: "35-after-send", recording: false, notes: Samples.notes, tab: .after, event: (60, -2),
                summaryJSON: Samples.summaryJSON, height: 640,
                adjust: { model in
                    model.meetingActions = [
                        MeetingSendAction(plugin: "archive", hook: 0, label: "Archive"),
                        MeetingSendAction(plugin: "crm", hook: 0, label: "CRM"),
                        MeetingSendAction(plugin: "sharepoint", hook: 0, label: "SharePoint"),
                    ]
                    model.meetingSends = [
                        "sharepoint": MeetingSend(
                            state: .sent, detail: "alice/2026-12/2026-12-02 1000 Acme quarterly review.md"),
                        "archive": MeetingSend(state: .error, error: "the folder of the library does not exist"),
                    ]
                    model.project = ProjectState(
                        decision: ProjectDecision(project: "Acme", source: .suggested), names: ["Acme", "Northwind"],
                        reason: .attendees)
                }),
            PanelScenario(
                name: "14-after-email", recording: false, notes: Samples.notes, tab: .after, event: (60, -2),
                summaryJSON: Samples.summaryJSON, email: Samples.email, height: 760,
                adjust: { model in model.jump = .email }),
            PanelScenario(
                name: "20-transcript", notes: Samples.notes, tab: .transcript, event: (41, 19), brief: Samples.brief,
                transcript: true,
                adjust: { model in
                    model.segments = Samples.segments
                    model.coveredUntil = recordedSeconds - 64
                    model.transcriptQuery = L10n.fixture("hosting")
                    model.activeMatch = 1
                }),
            PanelScenario(
                name: "21-live-panel", notes: Samples.notes, answers: [Samples.minuteAnswer], tab: .live, height: 820,
                files: [LiveTranscript.panelFile: Samples.panel, LiveTranscript.cardsFile: Samples.cards],
                adjust: { model in
                    model.insertedPanelItems = [L10n.fixture("tasks·920.0·Send Alice the final feature list")]
                }),
            PanelScenario(
                name: "22-you-were-mentioned", notes: Samples.notes, tab: .live, height: 640,
                files: [LiveTranscript.panelFile: Samples.panel],
                adjust: { model in
                    let mention = Mention(
                        atSeconds: 2395, text: L10n.fixture("Sam, can you show us how it would look in the PDF?"),
                        reason: "name")
                    model.namedMention = mention
                    model.mention = mention
                    model.panelOpen = false
                }),
            PanelScenario(
                name: "23-cards", notes: Samples.notes, answers: [Samples.summaryAnswer], tab: .live, height: 600,
                files: [LiveTranscript.cardsFile: Samples.cards],
                adjust: { model in model.cards = Array(model.cards.suffix(3)) }),
            PanelScenario(
                name: "34-short-notes-with-brief", notes: Samples.notes, tab: .notes, event: (41, 19),
                brief: Samples.brief, height: 260),
            PanelScenario(
                name: "15-after-no-email", recording: false, notes: Samples.notes, tab: .after, event: (60, -2),
                summaryJSON: Samples.summaryJSON, height: 640, adjust: { model in model.jump = .email }),
        ]
    }
}
