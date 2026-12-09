import Foundation

public struct TaskSendAction: Hashable, Sendable {
    public var plugin: String
    public var hook: Int
    public var label: String

    public init(plugin: String, hook: Int, label: String) {
        self.plugin = plugin
        self.hook = hook
        self.label = label
    }

    public var key: String { "send-\(plugin)-\(hook)" }
}

public struct SentTask: Decodable, Equatable, Sendable {
    public var id: Int
    public var ref: String
    public var url: String?
}

public struct TaskSendResponse: Decodable, Equatable, Sendable {
    public var sent: [SentTask]
    public var already: [Int]
}
