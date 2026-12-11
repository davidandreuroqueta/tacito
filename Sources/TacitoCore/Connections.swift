import Foundation

public struct AIConnection: Decodable, Equatable, Sendable, Identifiable {
    public enum State: Equatable, Sendable { case connected, configured, notConfigured, unknown }

    public var id: String
    public var configured: Bool?
    public var configPath: String?
    public var connected: Bool
    public var name: String?
    public var version: String?
    public var firstSeen: String?
    public var lastSeen: String?
    public var sessions: Int
    public var calls: Int

    enum CodingKeys: String, CodingKey {
        case id, configured, connected, name, version, sessions, calls
        case configPath = "config_path"
        case firstSeen = "first_seen"
        case lastSeen = "last_seen"
    }

    public init(
        id: String, configured: Bool?, configPath: String? = nil, connected: Bool, name: String? = nil,
        version: String? = nil, firstSeen: String? = nil, lastSeen: String? = nil, sessions: Int = 0, calls: Int = 0
    ) {
        self.id = id
        self.configured = configured
        self.configPath = configPath
        self.connected = connected
        self.name = name
        self.version = version
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
        self.sessions = sessions
        self.calls = calls
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = ((try? container.decodeIfPresent(String.self, forKey: .id)) ?? nil) ?? ""
        configured = (try? container.decodeIfPresent(Bool.self, forKey: .configured)) ?? nil
        configPath = (try? container.decodeIfPresent(String.self, forKey: .configPath)) ?? nil
        connected = (try? container.decodeIfPresent(Bool.self, forKey: .connected)) ?? false
        name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? nil
        version = (try? container.decodeIfPresent(String.self, forKey: .version)) ?? nil
        firstSeen = (try? container.decodeIfPresent(String.self, forKey: .firstSeen)) ?? nil
        lastSeen = (try? container.decodeIfPresent(String.self, forKey: .lastSeen)) ?? nil
        sessions = (try? container.decodeIfPresent(Int.self, forKey: .sessions)) ?? 0
        calls = (try? container.decodeIfPresent(Int.self, forKey: .calls)) ?? 0
    }

    public var state: State {
        if connected { return .connected }
        switch configured {
        case .some(true): return .configured
        case .some(false): return .notConfigured
        case .none: return .unknown
        }
    }

    public var lastSeenDate: Date? { lastSeen.flatMap(Connections.date) }
}

public struct ConnectionsResponse: Decodable, Equatable, Sendable {
    public var clients: [AIConnection]
    public var unknown: [AIConnection]

    enum CodingKeys: String, CodingKey { case clients, unknown }

    public init(clients: [AIConnection], unknown: [AIConnection]) {
        self.clients = clients
        self.unknown = unknown
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        clients = ((try? container.decodeIfPresent([Lenient<AIConnection>].self, forKey: .clients)) ?? [])
            .compactMap(\.value).filter { !$0.id.isEmpty }
        unknown = ((try? container.decodeIfPresent([Lenient<AIConnection>].self, forKey: .unknown)) ?? [])
            .compactMap(\.value).map { item in
                var named = item
                if named.id.isEmpty { named.id = item.name ?? "?" }
                named.connected = true
                return named
            }
    }
}

public enum Connections {
    public static let arguments = ["connections"]
    public static let refreshInterval: Double = 30

    public static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let plain = formatter.date(from: text) { return plain }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }

    public static func connected(_ clients: [AIConnection]) -> [AIConnection] {
        clients.filter(\.connected).sorted { ($0.lastSeenDate ?? .distantPast) > ($1.lastSeenDate ?? .distantPast) }
    }

    public static func active(_ client: AIConnection, now: Date, within seconds: Double = 600) -> Bool {
        guard let seen = client.lastSeenDate else { return false }
        return now.timeIntervalSince(seen) <= seconds
    }
}
