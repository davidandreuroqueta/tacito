import Foundation

public enum CardState: String, Codable, Sendable {
    case ok, pending, error

    public init(from decoder: Decoder) throws {
        let raw = try? decoder.singleValueContainer().decode(String.self)
        self = raw.flatMap(CardState.init(rawValue:)) ?? .ok
    }
}

public struct CardField: Codable, Hashable, Sendable {
    public var label: String
    public var value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }

    enum CodingKeys: String, CodingKey { case label, value }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        label = (try? container.decode(String.self, forKey: .label)) ?? ""
        value = (try? container.decode(String.self, forKey: .value)) ?? ""
    }
}

public struct Card: Codable, Hashable, Sendable {
    public var plugin: String
    public var event: String
    public var id: String
    public var title: String?
    public var subtitle: String?
    public var fields: [CardField]
    public var url: String?
    public var state: CardState
    public var atSeconds: Double?

    public init(
        plugin: String, event: String = "live.segments", id: String, title: String? = nil, subtitle: String? = nil,
        fields: [CardField] = [], url: String? = nil, state: CardState = .ok, atSeconds: Double? = nil
    ) {
        self.plugin = plugin
        self.event = event
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.fields = fields
        self.url = url
        self.state = state
        self.atSeconds = atSeconds
    }

    enum CodingKeys: String, CodingKey {
        case plugin, event, id, title, subtitle, fields, url, state
        case atSeconds = "at_s"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        plugin = (try? container.decode(String.self, forKey: .plugin)) ?? ""
        event = (try? container.decode(String.self, forKey: .event)) ?? ""
        id = (try? container.decode(String.self, forKey: .id)) ?? ""
        title = try? container.decode(String.self, forKey: .title)
        subtitle = try? container.decode(String.self, forKey: .subtitle)
        fields = (try? container.decode([CardField].self, forKey: .fields)) ?? []
        url = try? container.decode(String.self, forKey: .url)
        state = (try? container.decode(CardState.self, forKey: .state)) ?? .ok
        atSeconds = try? container.decode(Double.self, forKey: .atSeconds)
    }

    public var key: String { "\(plugin)/\(event)/\(id)" }

    public var link: URL? {
        guard let text = url, let url = URL(string: text), ["https", "http"].contains(url.scheme?.lowercased() ?? "")
        else {
            return nil
        }
        return url
    }
}

public struct CardsResponse: Decodable, Sendable {
    public var cards: [Card]
}

extension Card {
    public static func readStored(_ data: Data) -> [Card]? {
        PipelineCommand.read([Card].self, LegacyKeys.upgrade(.liveCards, data))
    }
}
