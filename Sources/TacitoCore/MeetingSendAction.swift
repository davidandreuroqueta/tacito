import Foundation

public struct MeetingSendAction: Hashable, Sendable {
    public var plugin: String
    public var hook: Int
    public var label: String

    public init(plugin: String, hook: Int, label: String) {
        self.plugin = plugin
        self.hook = hook
        self.label = label
    }

    public var key: String { "meeting-send-\(plugin)-\(hook)" }
    public var notificationIdentifier: String { "\(MeetingSendAction.notificationPrefix)\(hook):\(plugin)" }

    public static let notificationPrefix = "SEND_MEETING:"

    public static func fromNotification(_ identifier: String) -> (plugin: String, hook: Int)? {
        guard identifier.hasPrefix(notificationPrefix) else { return nil }
        let rest = identifier.dropFirst(notificationPrefix.count)
        guard let colon = rest.firstIndex(of: ":"), let hook = Int(rest[..<colon]) else { return nil }
        let plugin = String(rest[rest.index(after: colon)...])
        return plugin.isEmpty ? nil : (plugin, hook)
    }
}

public struct MeetingSend: Decodable, Equatable, Sendable {
    public enum State: String, Decodable, Sendable {
        case pending, sent, error
    }

    public var state: State
    public var at: String?
    public var error: String?
    public var detail: String?

    public init(state: State, at: String? = nil, error: String? = nil, detail: String? = nil) {
        self.state = state
        self.at = at
        self.error = error
        self.detail = detail
    }
}

public struct MeetingSendResponse: Decodable, Equatable, Sendable {
    public var plugin: String
    public var state: MeetingSend.State
    public var at: String?
    public var detail: String?

    public var send: MeetingSend { MeetingSend(state: state, at: at, detail: detail) }
}

public enum MeetingSends {
    public static func read(meta data: Data) -> [String: MeetingSend] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return read(meta: object)
    }

    public static func read(meta object: [String: Any]) -> [String: MeetingSend] {
        guard let sends = object["sends"] as? [String: Any] else { return [:] }
        var found: [String: MeetingSend] = [:]
        for (plugin, raw) in sends {
            guard let raw = raw as? [String: Any], let value = raw["state"] as? String,
                let state = MeetingSend.State(rawValue: value)
            else { continue }
            found[plugin] = MeetingSend(
                state: state, at: raw["at"] as? String, error: raw["error"] as? String, detail: raw["detail"] as? String
            )
        }
        return found
    }
}
