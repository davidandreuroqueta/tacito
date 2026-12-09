import Foundation

public enum LiveMode: String, CaseIterable, Codable, Sendable {
    case summary
    case minute
    case five
    case questions
    case free

    public var title: String {
        switch self {
        case .summary: return L10n.text("Where are we?")
        case .minute: return L10n.text("Last minute")
        case .five: return L10n.text("Last 5 min")
        case .questions: return L10n.text("What should I ask?")
        case .free: return L10n.text("Question")
        }
    }

    public static let shortcuts: [LiveMode] = [.summary, .minute, .five, .questions]
}

public struct LiveAnswer: Codable, Hashable, Sendable {
    public var mode: String
    public var question: String?
    public var answer: String
    public var atSeconds: Double?
    public var time: String?
    public var coveredUntil: Double?
    public var seconds: Double?

    enum CodingKeys: String, CodingKey {
        case mode, question, answer, time
        case atSeconds = "at_s"
        case coveredUntil = "covered_until"
        case seconds
    }

    public init(
        mode: String, question: String? = nil, answer: String, atSeconds: Double? = nil, time: String? = nil,
        coveredUntil: Double? = nil, seconds: Double? = nil
    ) {
        self.mode = mode
        self.question = question
        self.answer = answer
        self.atSeconds = atSeconds
        self.time = time
        self.coveredUntil = coveredUntil
        self.seconds = seconds
    }

    public var title: String {
        if let question = question?.trimmingCharacters(in: .whitespacesAndNewlines), !question.isEmpty {
            return L10n.text("“%@”", question)
        }
        return LiveMode(rawValue: mode)?.title ?? mode
    }

    public var meta: String {
        var parts: [String] = []
        if let time, !time.isEmpty { parts.append(time) }
        if let covered = coveredUntil ?? atSeconds {
            parts.append(L10n.text("up to %@", WindowRules.duration(covered)))
        }
        if let seconds { parts.append(L10n.text("in %lld s", Int(seconds.rounded()))) }
        return parts.joined(separator: " · ")
    }
}

public enum LiveResult: Equatable, Sendable {
    case answer(LiveAnswer)
    case error(String)
}
