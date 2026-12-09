import Foundation

public enum NotesTab: String, CaseIterable, Sendable {
    case before = "before"
    case notes = "notes"
    case live = "live"
    case transcript = "transcript"
    case after = "after"

    public var title: String {
        switch self {
        case .before: return L10n.text("Before")
        case .notes: return L10n.text("Notes")
        case .live: return L10n.text("Live")
        case .transcript: return L10n.text("Transcript")
        case .after: return L10n.text("After")
        }
    }
}

public enum Tabs {
    public static func visible(
        recording: Bool, hasAnswers: Bool, hasSummary: Bool, withEvent: Bool = false,
        transcript: Bool = false
    ) -> [NotesTab] {
        var tabs: [NotesTab] = recording && withEvent ? [.before, .notes] : [.notes]
        if recording || hasAnswers { tabs.append(.live) }
        if recording && transcript { tabs.append(.transcript) }
        if hasSummary { tabs.append(.after) }
        return tabs
    }

    public static func initial(recording: Bool, hasSummary: Bool) -> NotesTab {
        !recording && hasSummary ? .after : .notes
    }

    public static func correct(_ current: NotesTab, visible: [NotesTab]) -> NotesTab {
        visible.contains(current) ? current : .notes
    }
}
