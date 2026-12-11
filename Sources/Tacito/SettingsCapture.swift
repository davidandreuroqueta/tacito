import Foundation
import TacitoCore

@MainActor
enum SettingsCapture {
    static func prepare(_ model: MainModel, page: SettingsPage, opened: String?) {
        MainWindowCapture.prepareSettings(model)
        model.settings.page = page
        model.settings.opened = opened
        model.settings.catalog = catalog()
        model.settings.usage = usage()
        model.settings.test = LLMTest(working: true, detail: "OK", seconds: 2.4)
        if opened != nil { model.reviewing = opened }
    }

    static func connect(_ model: MainModel) {
        model.section = .connect
        model.pythonPath = "/Users/you/tacito/pipeline/.venv/bin/python"
        let seen = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-240))
        let yesterday = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-90_000))
        model.connections = ConnectionsResponse(
            clients: [
                AIConnection(
                    id: "claude-code", configured: true, connected: true, name: "claude-code", lastSeen: seen,
                    sessions: 14, calls: 52),
                AIConnection(id: "claude-desktop", configured: true, connected: false),
                AIConnection(
                    id: "codex", configured: true, connected: true, name: "codex-mcp-client", lastSeen: yesterday,
                    sessions: 3, calls: 9),
                AIConnection(id: "cursor", configured: false, connected: false),
                AIConnection(id: "vscode", configured: false, connected: false),
                AIConnection(id: "gemini", configured: false, connected: false),
                AIConnection(id: "devin", configured: nil, connected: false),
                AIConnection(id: "opencode", configured: false, connected: false),
            ], unknown: [])
    }

    static func snapshot() -> AppSettings? {
        let json = #"""
            {"me": "Sam Taylor", "language": "en", "engine": "whisper_cpp",
             "engines": ["whisper_cpp", "mlx_whisper", "parakeet", "elevenlabs"],
             "voices_enabled": true, "summary_enabled": true, "summary_structured": true,
             "email_style": null, "my_email": "sam.taylor@acme.example",
             "llm": {"provider": "claude-code", "providers": ["claude-code", "anthropic", "openai-compatible"],
                     "models": {"default": null, "summary": null, "after": null, "email": null, "live": null, "brief": null},
                     "effective": {"summary": "haiku", "after": "haiku", "email": "haiku", "live": "haiku", "brief": "haiku"},
                     "anthropic": {"base_url": "https://api.anthropic.com", "key_set": false},
                     "openai_compatible": {"base_url": "http://localhost:11434/v1", "key_set": false, "key_required": false},
                     "claude_code": {"found": true, "path": "/Users/you/.local/bin/claude"}}}
            """#
        return try? JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
    }

    static func catalog() -> [CatalogPlugin] {
        let json = #"""
            {"dir": "/Users/you/tacito/plugins", "plugins": [
              {"name": "apple-notes", "version": "0.1.0", "description": "\#(L10n.fixture("Creates one Apple Notes note per meeting with its summary, tasks and your notes"))",
               "display_name": "Apple Notes", "summary": "\#(L10n.fixture("One note per meeting, with the summary and the tasks"))",
               "category": "notes", "author": "Tácito", "symbol": "note.text", "tint": "#F5B700",
               "scopes": ["meeting.meta", "summary", "tasks", "notes"], "events": ["meeting.processed"], "installed": false},
              {"name": "linear", "version": "0.1.0", "description": "\#(L10n.fixture("Send meeting tasks to Linear"))",
               "display_name": "Linear", "summary": "\#(L10n.fixture("Turns meeting tasks into Linear issues"))",
               "category": "tasks", "author": "Tácito", "symbol": "checklist", "tint": "#5E6AD2",
               "scopes": ["meeting.meta", "tasks"], "events": ["task.send"], "installed": true},
              {"name": "issue-keys", "version": "0.1.0", "description": "\#(L10n.fixture("Shows a card when someone mentions an issue key such as ACME-12 during a meeting."))",
               "display_name": "Issue keys", "summary": "\#(L10n.fixture("A card when someone says an issue key"))",
               "category": "live", "author": "Tácito", "symbol": "number", "tint": "#0A84FF",
               "readme": "# Issue keys\n\n\#(L10n.fixture("Listens to what is said while you record and shows a card with the issue when someone mentions a key such as ACME-12."))",
               "scopes": ["segments"], "events": ["live.segments"], "installed": true}]}
            """#
        return (try? JSONDecoder().decode(CatalogResponse.self, from: Data(json.utf8)))?.plugins ?? []
    }

    static func usage() -> UsageReport? {
        let json = #"""
            {"since": "2026-11-11T00:00:00", "calls": 42,
             "by_role": {"summary": {"calls": 12, "input_tokens": 410000, "output_tokens": 18000, "cost_usd": 0.52},
                         "live": {"calls": 26, "input_tokens": 230000, "output_tokens": 9000, "cost_usd": 0.27},
                         "email": {"calls": 4, "input_tokens": 12000, "output_tokens": 2400, "cost_usd": 0.02}},
             "by_provider": {}, "total": {"calls": 42, "input_tokens": 652000, "output_tokens": 29400, "cost_usd": 0.81}}
            """#
        return try? JSONDecoder().decode(UsageReport.self, from: Data(json.utf8))
    }
}
