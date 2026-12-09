import Foundation

public struct Mention: Codable, Hashable, Sendable {
    public var atSeconds: Double
    public var text: String
    public var reason: String

    enum CodingKeys: String, CodingKey {
        case text, reason
        case atSeconds = "at_s"
    }

    public init(atSeconds: Double, text: String, reason: String) {
        self.atSeconds = atSeconds
        self.text = text
        self.reason = reason
    }
}

public struct CatchUp: Decodable, Equatable, Sendable {
    public var coveredUntil: Double?
    public var mentions: [Mention]

    enum CodingKeys: String, CodingKey {
        case coveredUntil = "covered_until"
        case mentions = "new_mentions"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        coveredUntil = try container.decodeIfPresent(Double.self, forKey: .coveredUntil)
        mentions = try container.decodeIfPresent([Mention].self, forKey: .mentions) ?? []
    }
}

public enum PanelGroup: String, CaseIterable, Sendable {
    case decisions
    case tasks
    case questions

    public var title: String {
        switch self {
        case .decisions: return L10n.text("Decisions")
        case .tasks: return L10n.text("Tasks")
        case .questions: return L10n.text("Questions")
        }
    }

    public var singular: String {
        switch self {
        case .decisions: return L10n.text("Decision")
        case .tasks: return L10n.text("Task")
        case .questions: return L10n.text("Question")
        }
    }
}

public struct PanelItem: Codable, Hashable, Sendable {
    public var text: String
    public var atSeconds: Double?
    public var owner: String?

    enum CodingKeys: String, CodingKey {
        case text, owner
        case atSeconds = "at_s"
    }

    public init(text: String, atSeconds: Double? = nil, owner: String? = nil) {
        self.text = text
        self.atSeconds = atSeconds
        self.owner = owner
    }

    public var line: String {
        guard let owner = owner?.trimmingCharacters(in: .whitespaces), !owner.isEmpty else { return text }
        return "\(owner): \(text)"
    }
}

public struct LivePanel: Decodable, Equatable, Sendable {
    public var decisions: [PanelItem]
    public var tasks: [PanelItem]
    public var questions: [PanelItem]
    public var coveredUntil: Double
    public var isNew: Bool
    public var mentions: [Mention]

    enum CodingKeys: String, CodingKey {
        case decisions, tasks, questions
        case isNew = "new"
        case coveredUntil = "covered_until"
        case mentions = "new_mentions"
    }

    public init(
        decisions: [PanelItem] = [], tasks: [PanelItem] = [], questions: [PanelItem] = [],
        coveredUntil: Double = 0, isNew: Bool = true, mentions: [Mention] = []
    ) {
        self.decisions = decisions
        self.tasks = tasks
        self.questions = questions
        self.coveredUntil = coveredUntil
        self.isNew = isNew
        self.mentions = mentions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        decisions = try container.decodeIfPresent([PanelItem].self, forKey: .decisions) ?? []
        tasks = try container.decodeIfPresent([PanelItem].self, forKey: .tasks) ?? []
        questions = try container.decodeIfPresent([PanelItem].self, forKey: .questions) ?? []
        coveredUntil = try container.decodeIfPresent(Double.self, forKey: .coveredUntil) ?? 0
        isNew = try container.decodeIfPresent(Bool.self, forKey: .isNew) ?? true
        mentions = try container.decodeIfPresent([Mention].self, forKey: .mentions) ?? []
    }

    public static func read(_ data: Data) -> LivePanel? {
        PipelineCommand.read(LivePanel.self, LegacyKeys.upgrade(.livePanel, data))
    }

    public func items(_ group: PanelGroup) -> [PanelItem] {
        switch group {
        case .decisions: return decisions
        case .tasks: return tasks
        case .questions: return questions
        }
    }

    public var isEmpty: Bool { decisions.isEmpty && tasks.isEmpty && questions.isEmpty }

    public static func next(previous: LivePanel?, result: Result<LivePanel, CommandFailure>) -> LivePanel? {
        guard case .success(let panel) = result else { return previous }
        return panel.isNew || previous == nil ? panel : previous
    }

    public static func quote(_ item: PanelItem, group: PanelGroup) -> String {
        var head = "> **\(group.singular)**"
        if let atSeconds = item.atSeconds { head += " · \(WindowRules.duration(atSeconds))" }
        return head + "\n> " + item.line.replacingOccurrences(of: "\n", with: " ")
    }
}

public struct NamedNotice: Equatable, Sendable {
    public private(set) var mention: Mention?
    public private(set) var until: Date?

    public init() {}

    public mutating func receive(_ mentions: [Mention], now: Date) {
        guard let latest = mentions.max(by: { $0.atSeconds < $1.atSeconds }) else { return }
        mention = latest
        until = now.addingTimeInterval(LiveTranscript.namingDuration)
    }

    public func visible(now: Date) -> Mention? {
        guard let until, now < until else { return nil }
        return mention
    }

    public static func chip(_ mention: Mention) -> String {
        L10n.text("You were mentioned · %@", WindowRules.duration(mention.atSeconds))
    }
}
