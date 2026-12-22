import AppKit
import SwiftUI
import TacitoCore

@MainActor
final class PanelModel: ObservableObject {
    enum NotebookState: Equatable { case recording, finished, loose }
    struct Notice: Equatable {
        var title: String
        var text: String
    }

    @Published var state: NotebookState = .loose
    @Published var title = ""
    @Published var seconds: Double = 0
    @Published var hiddenWhenSharing = true
    @Published var tabs: [NotesTab] = [.notes]
    @Published var tab: NotesTab = .notes {
        didSet { if tab != oldValue { onTab?(tab) } }
    }
    @Published var answers: [LiveAnswer] = []
    @Published var thinking: (mode: LiveMode, question: String?)? = nil
    @Published var liveError: Notice?
    @Published var insertedAnswers: Set<Int> = []
    @Published var question = ""
    @Published var summary: String?
    @Published var hasTranscript = false
    @Published var footerNotice: String?
    @Published var notesProblem: String?
    @Published var timing: EventTiming?
    @Published var now = Date()
    @Published var brief: Brief?
    @Published var briefLoading = false
    @Published var briefError: String?
    @Published var goalsError: String?
    @Published var goals: [Goal] = []
    @Published var goalsNotice = false
    @Published var meetingSummary: MeetingSummary?
    @Published var playing: String?
    @Published var busyActions: Set<String> = []
    @Published var afterError: String?
    @Published var email: EmailDraft?
    @Published var copied = false
    @Published var jump: AfterJump?
    @Published var segments: [Segment] = []
    @Published var coveredUntil: Double = 0
    @Published var transcriptQuery = ""
    @Published var speakerFilter: SpeakerFilter = .all
    @Published var activeMatch = 0
    @Published var livePanel: LivePanel?
    @Published var panelOpen = true
    @Published var insertedPanelItems: Set<String> = []
    @Published var namedMention: Mention?
    @Published var mention: Mention?
    @Published var cards: [Card] = []
    @Published var taskActions: [TaskSendAction] = []
    @Published var meetingActions: [MeetingSendAction] = []
    @Published var meetingSends: [String: MeetingSend] = [:]
    @Published var project: ProjectState?

    var onTab: ((NotesTab) -> Void)?
    var onCapture: () -> Void = {}
    var onToggleSharing: () -> Void = {}
    var onClose: () -> Void = {}
    var onQuery: (LiveMode, String?) -> Void = { _, _ in }
    var onInsert: (LiveAnswer) -> Bool = { _ in false }
    var onOpenFolder: () -> Void = {}
    var onOpenTranscript: () -> Void = {}
    var onGoalsChanged: ([Goal]) -> Void = { _ in }
    var onCloseNotice: () -> Void = {}
    var onOpenPrevious: (String) -> Void = { _ in }
    var onPlayAt: (Double, String) -> Void = { _, _ in }
    var onStopPlayback: () -> Void = {}
    var onMarkTask: (Int, Bool) -> Void = { _, _ in }
    var onSendTasks: (TaskSendAction, [Int]) -> Void = { _, _ in }
    var onSendMeeting: (MeetingSendAction) -> Void = { _ in }
    var onProject: (ProjectChoice) -> Void = { _ in }
    var onOpenURL: (URL) -> Void = { _ in }
    var onWriteEmail: () -> Void = {}
    var onEmailEdited: (EmailDraft) -> Void = { _ in }
    var onCopy: () -> Void = {}
    var onOutlook: () -> Void = {}
    var onInsertFromPanel: (PanelItem, PanelGroup) -> Bool = { _, _ in false }

    var hasPassiveLive: Bool {
        !(livePanel?.isEmpty ?? true) || cards.contains { $0.event == "live.segments" } || mention != nil
    }

    var pendingCount: Int {
        goals.filter { !$0.covered && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.count
    }

    var canAsk: Bool { state == .recording }

    func editEmail(_ part: WritableKeyPath<EmailDraft, String>, _ text: String) {
        email?[keyPath: part] = text
        if let email { onEmailEdited(email) }
    }

    static func key(_ answer: LiveAnswer) -> Int {
        var hasher = Hasher()
        hasher.combine(answer.mode)
        hasher.combine(answer.question)
        hasher.combine(answer.answer)
        hasher.combine(answer.time)
        hasher.combine(answer.atSeconds)
        return hasher.finalize()
    }

    var footer: String {
        if let warning = notesProblem ?? footerNotice { return warning }
        switch tab {
        case .before:
            return briefLoading
                ? L10n.text("Preparing the brief from your earlier meetings…")
                : L10n.text("Brief made from your earlier meetings · stays on this Mac")
        case .notes: return L10n.text("Paste or drag screenshots (⌃⇧⌘4 and ⌘V) · ⌥⌘N hides")
        case .live:
            return canAsk
                ? L10n.text("Only answers when you ask · local transcription")
                : L10n.text("Answers saved during the meeting")
        case .transcript:
            return hiddenWhenSharing
                ? L10n.text("Local transcript · hidden when sharing the screen")
                : L10n.text("Local transcript · visible when sharing the screen")
        case .after:
            return meetingSummary == nil
                ? L10n.text("Meeting summary · read only")
                : L10n.text("Your notes in ink, the AI's in grey · nothing is sent on its own")
        }
    }
}
