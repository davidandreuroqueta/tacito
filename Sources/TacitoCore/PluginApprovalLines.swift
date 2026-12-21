import Foundation

public struct ApprovalLine: Equatable, Sendable {
    public var title: String
    public var detail: String
    public var isCode: Bool

    public init(title: String, detail: String, isCode: Bool = true) {
        self.title = title
        self.detail = detail
        self.isCode = isCode
    }
}

extension Plugins {
    public static func approvalLines(_ plugin: PluginInfo) -> [ApprovalLine] {
        let commands =
            plugin.servers.filter { $0.kind == "stdio" }.compactMap(\.command)
            + plugin.hooks.filter { $0.kind == "command" }.compactMap(\.command)
        let variables = plugin.servers.flatMap { $0.env ?? [] } + plugin.hooks.flatMap { $0.env ?? [] }
        let headers = plugin.servers.flatMap { $0.headers ?? [] }
        let calls = plugin.hooks.compactMap { hook in
            hook.tool.map { [$0, hook.input].compactMap { $0 }.joined(separator: "\n") }
        }
        let events = plugin.hooks.map(\.event)
        return commands.map { ApprovalLine(title: L10n.text("Runs"), detail: $0) }
            + plugin.servers.compactMap(\.url).map { ApprovalLine(title: L10n.text("Connects to"), detail: $0) }
            + list(variables, title: L10n.text("Gets these environment variables"), separator: ", ")
            + list(headers, title: L10n.text("Sends these headers"), separator: ", ")
            + calls.map { ApprovalLine(title: L10n.text("Calls"), detail: $0) }
            + plugin.hooks.compactMap(\.match).map {
                ApprovalLine(title: L10n.text("When someone says"), detail: $0)
            }
            + list(plugin.scopes.map { PluginWords.scope($0).text }, title: L10n.text("Receives"))
            + list(events.map { PluginWords.event($0).text }, title: L10n.text("When"))
    }

    private static func list(_ items: [String], title: String, separator: String? = nil) -> [ApprovalLine] {
        let once = items.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        guard !once.isEmpty else { return [] }
        return [
            ApprovalLine(title: title, detail: once.joined(separator: separator ?? "\n"), isCode: separator != nil)
        ]
    }
}
