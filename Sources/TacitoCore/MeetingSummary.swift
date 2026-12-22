import Foundation

public enum Author: String, Codable, Equatable, Sendable {
    case notes
    case ai

    public init(from decoder: Decoder) throws {
        self = (try? decoder.singleValueContainer().decode(String.self)) == "notes" ? .notes : .ai
    }
}

public struct SummaryPoint: Codable, Equatable, Hashable, Sendable {
    public var text: String
    public var author: Author
    public var atSeconds: Double?

    enum CodingKeys: String, CodingKey {
        case text, author
        case atSeconds = "at_s"
    }

    public init(text: String, author: Author, atSeconds: Double? = nil) {
        self.text = text
        self.author = author
        self.atSeconds = atSeconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = try container.decode(String.self, forKey: .text)
        author = try container.decodeIfPresent(Author.self, forKey: .author) ?? .ai
        atSeconds = try container.decodeIfPresent(Double.self, forKey: .atSeconds)
    }
}

public struct SummarySection: Codable, Equatable, Hashable, Sendable {
    public var title: String
    public var points: [SummaryPoint]

    public init(title: String, points: [SummaryPoint]) {
        self.title = title
        self.points = points
    }
}

public struct MeetingSummary: Codable, Equatable, Sendable {
    public var template: String?
    public var sections: [SummarySection]
    public var tasks: [MeetingTask]
    public var untouchedGoals: [String]

    enum CodingKeys: String, CodingKey {
        case template, sections, tasks
        case untouchedGoals = "untouched_goals"
    }

    public init(
        template: String? = nil, sections: [SummarySection], tasks: [MeetingTask] = [], untouchedGoals: [String] = []
    ) {
        self.template = template
        self.sections = sections
        self.tasks = tasks
        self.untouchedGoals = untouchedGoals
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        template = try container.decodeIfPresent(String.self, forKey: .template)
        sections = try container.decodeIfPresent([SummarySection].self, forKey: .sections) ?? []
        tasks = try container.decodeIfPresent([MeetingTask].self, forKey: .tasks) ?? []
        untouchedGoals = try container.decodeIfPresent([String].self, forKey: .untouchedGoals) ?? []
    }

    public var openCount: Int { tasks.filter { !$0.done }.count }
    public func texts(of ids: [Int]) -> [String] { tasks.filter { ids.contains($0.id) }.map(\.text) }
    public func pendingIds(for plugin: String) -> [Int] {
        tasks.filter { !$0.done && $0.links[plugin] == nil }.map(\.id)
    }
}
