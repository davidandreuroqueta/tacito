import Foundation

public struct ImportNotice: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case working, done, problem }

    public let kind: Kind
    public let text: String

    public init(_ kind: Kind, _ text: String) {
        self.kind = kind
        self.text = text
    }

    public static func working(on file: String, position: Int, total: Int) -> ImportNotice {
        ImportNotice(
            .working,
            total > 1
                ? L10n.text("Importing “%@” from the phone (%lld of %lld)…", file, position, total)
                : L10n.text("Importing “%@” from the phone…", file))
    }
}

public struct PhoneImportReport: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let file: String
        public let outcome: PhoneImportOutcome

        public init(file: String, outcome: PhoneImportOutcome) {
            self.file = file
            self.outcome = outcome
        }
    }

    public static let maxLines = 3

    public let entries: [Entry]
    public let blocked: Phrase?

    public init(entries: [Entry], blocked: Phrase? = nil) {
        self.entries = entries
        self.blocked = blocked
    }

    private var meetings: [ImportedMeeting] { entries.compactMap(\.outcome.meeting) }

    public var meetingToOpen: ImportedMeeting? { meetings.count == 1 ? meetings.first : nil }

    public var severalMeetings: Bool { meetings.count > 1 }

    public var notice: ImportNotice? {
        if let blocked { return ImportNotice(.problem, L10n.text("Nothing was imported. %@", blocked.text)) }
        let problems = entries.compactMap(Self.problem)
        var lines = problems + entries.compactMap(Self.repetition)
        let imported = entries.filter { if case .imported = $0.outcome { true } else { false } }.count
        if severalMeetings, imported > 0 { lines.insert(L10n.text("%lld meetings imported", imported), at: 0) }
        guard !lines.isEmpty else { return nil }
        let hidden = lines.count - Self.maxLines
        if hidden > 1 { lines = lines.prefix(Self.maxLines) + [L10n.text("and %lld more", hidden)] }
        return ImportNotice(problems.isEmpty ? .done : .problem, lines.joined(separator: "\n"))
    }

    private static func problem(_ entry: Entry) -> String? {
        switch entry.outcome {
        case .imported, .alreadyThere: return nil
        case .anotherKindOfFile:
            return L10n.text(
                "“%@” is not a meeting from the phone app, or the file is damaged. Nothing was imported from it.",
                entry.file)
        case .failed(let reason): return L10n.text("I could not import “%@”: %@", entry.file, reason.text)
        }
    }

    private static func repetition(_ entry: Entry) -> String? {
        guard case .alreadyThere(let meeting) = entry.outcome else { return nil }
        return L10n.text("“%@” was already in Tácito, so it was not imported again.", meeting.title)
    }
}
