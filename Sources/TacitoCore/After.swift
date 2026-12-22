import Foundation

public struct EmailDraft: Codable, Equatable, Sendable {
    public var subject: String
    public var body: String
    public var to: [String]

    public init(subject: String, body: String, to: [String] = []) {
        self.subject = subject
        self.body = body
        self.to = to
    }
}

public enum AfterJump: String, CaseIterable, Sendable {
    case summary = "summary"
    case tasks = "tasks"
    case email = "email"

    public var title: String {
        switch self {
        case .summary: return L10n.text("Summary")
        case .tasks: return L10n.text("Tasks")
        case .email: return L10n.text("Email")
        }
    }
}

public enum After {
    public static let fileName = MeetingFiles.summary
    public static let emailFileName = MeetingFiles.email
    public static let audioMargin: Double = 5
    public static let budget: Double = 360

    public static func read(_ data: Data) -> MeetingSummary? {
        guard data.count <= 1_000_000 else { return nil }
        return PipelineCommand.read(MeetingSummary.self, LegacyKeys.upgrade(.summary, data))
    }

    public static func audioStart(at seconds: Double) -> Double { max(0, seconds - audioMargin) }

    public static func audio(files: [String]) -> String? { Voices.audio(track: "others", files: files) }

    public static func taskArguments(folder: String, id: Int, text: String, done: Bool) -> [String] {
        ["task", folder, String(id), "--done", done ? "true" : "false", "--text", text]
    }

    public static func emailArguments(folder: String) -> [String] { ["email", folder] }

    public static func readEmail(_ text: String) -> EmailDraft? {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard let first = lines.first, let label = ["Subject:", "Asunto:"].first(where: first.hasPrefix) else {
            return nil
        }
        let subject = first.dropFirst(label.count).trimmingCharacters(in: .whitespaces)
        let body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return EmailDraft(subject: subject, body: body)
    }

    public static func recipients(_ attendees: [Attendee], me: String) -> [String] {
        attendees.filter { !People.isMe($0.name, me: me) }.compactMap(\.email).filter(Mailto.isValid)
    }

    public static func emailText(_ draft: EmailDraft) -> String { "Subject: \(draft.subject)\n\n\(draft.body)\n" }

    public static func taskDate(_ iso: String?) -> String? {
        guard let iso, iso.count == 10 else { return nil }
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return nil }
        let months = [
            L10n.text("Jan"), L10n.text("Feb"), L10n.text("Mar"), L10n.text("Apr"), L10n.text("May"), L10n.text("Jun"),
            L10n.text("Jul"), L10n.text("Aug"), L10n.text("Sep"), L10n.text("Oct"), L10n.text("Nov"), L10n.text("Dec"),
        ]
        return "\(parts[2]) \(months[parts[1] - 1])"
    }
}
