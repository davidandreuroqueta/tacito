import Foundation

public struct AIClient: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case command
        case config
    }

    public let id: String
    public let name: String
    public let symbol: String
    public let kind: Kind
    public let location: String?
    public let snippet: String
}

public enum AIClients {
    public static let serverName = "tacito"

    public static let tools = ["search_meetings", "transcript", "open_tasks", "person"]

    public static func arguments() -> [String] { PipelineCommand.invocation(["mcp"]) }

    public static func logo(_ id: String) -> URL? { Bundle.module.url(forResource: id, withExtension: "svg") }

    public static func all(python: String) -> [AIClient] {
        let serverArguments = arguments()
        let line = ([python] + serverArguments).map(shellQuoted).joined(separator: " ")
        let server: [String: Any] = ["command": python, "args": serverArguments]
        return [
            AIClient(
                id: "claude-code", name: "Claude Code", symbol: "terminal", kind: .command, location: nil,
                snippet: "claude mcp add --scope user \(serverName) -- \(line)"),
            AIClient(
                id: "claude-desktop", name: "Claude Desktop", symbol: "macwindow", kind: .config,
                location: "~/Library/Application Support/Claude/claude_desktop_config.json",
                snippet: json(["mcpServers": [serverName: server]])),
            AIClient(
                id: "codex", name: "Codex", symbol: "chevron.left.forwardslash.chevron.right", kind: .command,
                location: nil, snippet: "codex mcp add \(serverName) -- \(line)"),
            AIClient(
                id: "cursor", name: "Cursor", symbol: "cursorarrow.rays", kind: .config, location: "~/.cursor/mcp.json",
                snippet: json([
                    "mcpServers": [serverName: ["type": "stdio", "command": python, "args": serverArguments]]
                ])),
            AIClient(
                id: "vscode", name: "VS Code", symbol: "curlybraces", kind: .command, location: nil,
                snippet: "code --add-mcp "
                    + shellQuoted(
                        compactJSON(["name": serverName, "type": "stdio", "command": python, "args": serverArguments]))),
            AIClient(
                id: "gemini", name: "Gemini CLI", symbol: "sparkles", kind: .config,
                location: "~/.gemini/settings.json",
                snippet: json(["mcpServers": [serverName: server]])),
            AIClient(
                id: "devin", name: "Devin Desktop", symbol: "wind", kind: .command, location: nil,
                snippet: "devin mcp add -s user \(serverName) -- \(line)"),
            AIClient(
                id: "opencode", name: "OpenCode", symbol: "terminal.fill", kind: .command, location: nil,
                snippet: "opencode mcp add \(serverName) --global -- \(line)"),
            AIClient(
                id: "other", name: "Other", symbol: "ellipsis.curlybraces", kind: .config, location: nil,
                snippet: json(["mcpServers": [serverName: server]])),
        ]
    }

    static func shellQuoted(_ text: String) -> String {
        let safe = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_./=:@+%,")
        if !text.isEmpty && text.unicodeScalars.allSatisfy({ safe.contains($0) }) { return text }
        return "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    static func compactJSON(_ value: [String: Any]) -> String {
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]),
            let text = String(data: data, encoding: .utf8)
        else { return "" }
        return text
    }

    static func json(_ value: [String: Any]) -> String {
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
            let text = String(data: data, encoding: .utf8)
        else { return "" }
        return text.replacingOccurrences(of: "\" : ", with: "\": ")
    }
}
