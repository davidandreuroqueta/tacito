import Foundation

public struct ApprovalLine: Equatable, Sendable {
    public var title: String
    public var detail: String

    public init(title: String, detail: String) {
        self.title = title
        self.detail = detail
    }
}

public enum Plugins {
    public static let listArguments = ["plugins", "list", "--json"]
    public static let sendTimePerTask: Double = 130
    public static let sendMinTimeout: Double = 360
    public static let sendMaxTimeout: Double = 3600

    public static func enableArguments(name: String, hash: String) -> [String] {
        ["plugins", "enable", name, "--hash", hash]
    }

    public static func disableArguments(name: String) -> [String] { ["plugins", "disable", name] }

    public static func configArguments(name: String, key: String, unset: Bool) -> [String] {
        ["plugins", "config", name, key] + (unset ? ["--unset"] : [])
    }

    public static func configValue(_ raw: String, sensitive: Bool) -> String? {
        let value = sensitive ? raw : raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    public static func taskSendArguments(folder: String, action: TaskSendAction, ids: [Int]) -> [String] {
        var arguments = ["tasks", "send", folder, "--plugin", action.plugin, "--hook", String(action.hook)]
        if !ids.isEmpty { arguments += ["--ids", ids.map(String.init).joined(separator: ",")] }
        return arguments
    }

    public static func meetingSendArguments(folder: String, action: MeetingSendAction) -> [String] {
        ["send", folder, "--plugin", action.plugin, "--hook", String(action.hook)]
    }

    public static func sendTimeout(count: Int) -> Double {
        min(sendMaxTimeout, max(sendMinTimeout, Double(max(count, 1)) * sendTimePerTask))
    }

    public static func taskActions(_ plugins: [PluginInfo]) -> [TaskSendAction] {
        plugins.filter { $0.status == .enabled }
            .flatMap { plugin in
                plugin.hooks.filter { $0.event == "task.send" }
                    .map { hook in
                        TaskSendAction(
                            plugin: plugin.name, hook: hook.index,
                            label: hook.label.flatMap { $0.isEmpty ? nil : $0 } ?? plugin.name)
                    }
            }
            .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    public static func meetingActions(_ plugins: [PluginInfo]) -> [MeetingSendAction] {
        plugins.filter { $0.status == .enabled }
            .flatMap { plugin in
                plugin.hooks.filter { $0.event == "meeting.send" }
                    .map { hook in
                        MeetingSendAction(
                            plugin: plugin.name, hook: hook.index,
                            label: hook.label.flatMap { $0.isEmpty ? nil : $0 } ?? plugin.name)
                    }
            }
            .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    public static func approvalLines(_ plugin: PluginInfo) -> [ApprovalLine] {
        var commands: [String] = plugin.servers.filter { $0.kind == "stdio" }.compactMap(\.command)
        commands += plugin.hooks.filter { $0.kind == "command" }.compactMap(\.command)
        var lines = commands.map { ApprovalLine(title: L10n.text("Runs"), detail: $0) }
        lines += plugin.servers.compactMap(\.url).map { ApprovalLine(title: L10n.text("Connects to"), detail: $0) }
        if !plugin.scopes.isEmpty {
            lines.append(ApprovalLine(title: L10n.text("Receives"), detail: plugin.scopes.joined(separator: ", ")))
        }
        var events: [String] = []
        for hook in plugin.hooks where !events.contains(hook.event) { events.append(hook.event) }
        if !events.isEmpty {
            lines.append(ApprovalLine(title: L10n.text("When"), detail: events.joined(separator: ", ")))
        }
        return lines
    }
}
