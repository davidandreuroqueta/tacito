import Foundation
import TacitoCore

enum DetailTab: String, CaseIterable {
    case notes, summary, transcript

    var title: String {
        switch self {
        case .notes: return L10n.text("My notes")
        case .summary: return L10n.text("Overview")
        case .transcript: return L10n.text("Transcript")
        }
    }
}

struct MeetingHeader: Equatable {
    var folder: String
    var title: String
    var start: Date?
    var durationMin: Int?
    var app: String?
    var participants: [String]
    var hasVoices: Bool
    var processing: MeetingProcessing
    var busy = false
}

@MainActor
final class MeetingDetailModel: ObservableObject {
    @Published var header: MeetingHeader?
    @Published var tab: DetailTab = .summary
    @Published var notes = ""
    @Published var turns: [Turn] = []
    @Published var transcriptQuery = ""
    @Published var loading = false
    let panel = PanelModel()

    var onEditNotes: () -> Void = {}
    var onOpenFolder: () -> Void = {}
    var onOpenVoices: () -> Void = {}
    var onPlay: (Turn) -> Void = { _ in }
    var onProcess: (_ again: Bool) -> Void = { _ in }

    var hasSummary: Bool { panel.meetingSummary != nil || panel.summary != nil }
}

@MainActor
final class AssistantModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var input = ""
    @Published var thinking = false
    @Published var scoped = true
    @Published var session = Assistant.newSession()
    @Published var sessionInfo: AskSession?

    var onSend: (String) -> Void = { _ in }
    var onOpenSource: (AskSource) -> Void = { _ in }
    var onNewChat: () -> Void = {}

    func submit() {
        let question = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !thinking else { return }
        input = ""
        onSend(question)
    }
}

@MainActor
final class DictionaryModel: ObservableObject {
    @Published var terms: [String] = []
    @Published var base: [String] = []
    @Published var newTerm = ""
    @Published var busy = false
    @Published var error = ""
    @Published var loaded = false

    var onLoad: () -> Void = {}
    var onAdd: (String) -> Void = { _ in }
    var onRemove: (String) -> Void = { _ in }

    func submit() {
        let term = newTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, !busy else { return }
        newTerm = ""
        onAdd(term)
    }
}
