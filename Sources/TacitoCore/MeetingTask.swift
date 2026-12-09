import Foundation

public struct MeetingTask: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var text: String
    public var owner: String?
    public var due: String?
    public var atSeconds: Double?
    public var done: Bool
    public var links: [String: TaskLink]

    enum CodingKeys: String, CodingKey {
        case id, text, owner, due, done, links
        case atSeconds = "at_s"
    }

    public init(
        id: Int, text: String, owner: String? = nil, due: String? = nil, atSeconds: Double? = nil,
        done: Bool = false, links: [String: TaskLink] = [:]
    ) {
        self.id = id
        self.text = text
        self.owner = owner
        self.due = due
        self.atSeconds = atSeconds
        self.done = done
        self.links = links
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        owner = try container.decodeIfPresent(String.self, forKey: .owner)
        due = try container.decodeIfPresent(String.self, forKey: .due)
        atSeconds = try container.decodeIfPresent(Double.self, forKey: .atSeconds)
        done = try container.decodeIfPresent(Bool.self, forKey: .done) ?? false
        links = (try? container.decode([String: TaskLink].self, forKey: .links)) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(text, forKey: .text)
        try container.encode(owner, forKey: .owner)
        try container.encode(due, forKey: .due)
        try container.encode(atSeconds, forKey: .atSeconds)
        try container.encode(done, forKey: .done)
        try container.encode(links, forKey: .links)
    }
}

public struct TaskResponse: Decodable, Equatable, Sendable {
    public var task: MeetingTask
}
