import Foundation

public struct AskSource: Decodable, Equatable, Hashable, Sendable {
    public var folder: String
    public var title: String
    public var date: String

    public init(folder: String, title: String, date: String) {
        self.folder = folder
        self.title = title
        self.date = date
    }
}

public struct AskSession: Decodable, Equatable, Sendable {
    public var id: String
    public var turns: Int
    public var contextChars: Int
    public var newMeetings: Int
    public var reset: Bool

    enum CodingKeys: String, CodingKey {
        case id, turns, reset
        case contextChars = "context_chars"
        case newMeetings = "new_meetings"
    }

    public init(id: String, turns: Int, contextChars: Int, newMeetings: Int, reset: Bool) {
        self.id = id
        self.turns = turns
        self.contextChars = contextChars
        self.newMeetings = newMeetings
        self.reset = reset
    }
}

public struct SessionEnded: Decodable, Equatable, Sendable {
    public var ended: Bool
}

public struct AskResponse: Decodable, Equatable, Sendable {
    public var answer: String
    public var sources: [AskSource]
    public var session: AskSession?

    public init(answer: String, sources: [AskSource], session: AskSession? = nil) {
        self.answer = answer
        self.sources = sources
        self.session = session
    }
}

public struct ChatMessage: Equatable, Identifiable, Sendable {
    public enum Role: Equatable, Sendable { case user, assistant, failure }
    public var id: Int
    public var role: Role
    public var text: String
    public var sources: [AskSource]

    public init(id: Int, role: Role, text: String, sources: [AskSource] = []) {
        self.id = id
        self.role = role
        self.text = text
        self.sources = sources
    }
}

public struct GlossaryResponse: Decodable, Equatable, Sendable {
    public var terms: [String]
    public var base: [String]

    public init(terms: [String], base: [String]) {
        self.terms = terms
        self.base = base
    }
}

public enum Assistant {
    public static let budget: Double = 180
    public static let historyTurns = 4
    public static let maxQuestion = 2000

    public static func arguments(
        question: String, folder: String?, history: [ChatMessage], session: String? = nil
    ) -> [String] {
        var arguments = ["ask"]
        if let folder { arguments += ["--folder", folder] }
        if let session {
            return arguments + ["--session", session, "--", capped(question)]
        }
        let turns = pairs(history).suffix(historyTurns)
        if !turns.isEmpty,
            let data = try? JSONSerialization.data(
                withJSONObject: turns.map { ["question": $0.question, "answer": $0.answer] }, options: [.sortedKeys]),
            let json = String(data: data, encoding: .utf8)
        {
            arguments += ["--history", json]
        }
        return arguments + ["--", capped(question)]
    }

    static func capped(_ question: String) -> String {
        String(String.UnicodeScalarView(question.unicodeScalars.prefix(maxQuestion)))
    }

    public static func newSession() -> String {
        UUID().uuidString.lowercased()
    }

    public static func endSession(_ id: String) -> [String] { ["ask", "--end-session", id] }

    public static func pairs(_ messages: [ChatMessage]) -> [(question: String, answer: String)] {
        var result: [(question: String, answer: String)] = []
        var pending: String?
        for message in messages {
            switch message.role {
            case .user: pending = message.text
            case .assistant:
                if let question = pending { result.append((question, message.text)) }
                pending = nil
            case .failure: pending = nil
            }
        }
        return result
    }

    public static func glossaryArguments(add term: String) -> [String] { ["glossary", "add", term] }
    public static func glossaryArguments(remove term: String) -> [String] { ["glossary", "remove", term] }
    public static let glossaryList = ["glossary", "list"]
}

public enum Greeting {
    public enum Moment: Equatable, Sendable { case morning, afternoon, evening }

    public static func moment(hour: Int) -> Moment {
        switch hour {
        case 5..<12: return .morning
        case 12..<20: return .afternoon
        default: return .evening
        }
    }
}

public struct DayGroup: Equatable, Sendable, Identifiable {
    public enum Label: Equatable, Sendable {
        case today, yesterday
        case day(String)
    }
    public var label: Label
    public var meetings: [SearchResult]
    public var id: String { meetings.first?.date.prefix(10).description ?? "" }
}

public enum MeetingDays {
    public static func group(_ meetings: [SearchResult], today: String, yesterday: String) -> [DayGroup] {
        var groups: [DayGroup] = []
        for meeting in meetings {
            let day = String(meeting.date.prefix(10))
            if let last = groups.last, last.meetings.first.map({ String($0.date.prefix(10)) }) == day {
                groups[groups.count - 1].meetings.append(meeting)
            } else {
                let label: DayGroup.Label =
                    day == today ? .today : (day == yesterday ? .yesterday : .day(day))
                groups.append(DayGroup(label: label, meetings: [meeting]))
            }
        }
        return groups
    }
}
