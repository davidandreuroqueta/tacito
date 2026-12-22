import XCTest

@testable import TacitoCore

func oneLine(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: " ") }

final class PluginsTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    func testConfigValueNeverClearsAndKeepsSecretWhitespace() {
        XCTAssertNil(Plugins.configValue("", sensitive: true))
        XCTAssertNil(Plugins.configValue("", sensitive: false))
        XCTAssertNil(Plugins.configValue("  \n", sensitive: false))
        XCTAssertEqual(Plugins.configValue("  ACME ", sensitive: false), "ACME")
        XCTAssertEqual(Plugins.configValue(" k ey ", sensitive: true), " k ey ")
    }

    func testTaskSendArguments() {
        XCTAssertEqual(
            Plugins.taskSendArguments(
                folder: "/c", action: TaskSendAction(plugin: "linear", hook: 0, label: "Linear"), ids: [1, 3]),
            ["tasks", "send", "/c", "--plugin", "linear", "--hook", "0", "--ids", "1,3"])
        XCTAssertEqual(
            Plugins.taskSendArguments(
                folder: "/c", action: TaskSendAction(plugin: "crm", hook: 2, label: "CRM"), ids: []),
            ["tasks", "send", "/c", "--plugin", "crm", "--hook", "2"])
        XCTAssertEqual(TaskSendAction(plugin: "linear", hook: 0, label: "Linear").key, "send-linear-0")
        XCTAssertNotEqual(
            TaskSendAction(plugin: "linear", hook: 1, label: "B").key,
            TaskSendAction(plugin: "linear", hook: 0, label: "A").key)
    }

    func testTaskSendResponseAndErrors() throws {
        let ok =
            #"{"ok": true, "plugin": "linear", "sent": [{"id": 1, "ref": "ACME-12", "url": "https://linear.app/x"}], "already": [2], "errors": []}"#
        let response = try PipelineCommand.parse(TaskSendResponse.self, output: ok, code: 0).get()
        XCTAssertEqual(response.sent, [SentTask(id: 1, ref: "ACME-12", url: "https://linear.app/x")])
        XCTAssertEqual(response.already, [2])
        let bad =
            #"{"ok": false, "plugin": "linear", "sent": [], "already": [], "errors": [{"id": 3, "error": "no team"}]}"#
        XCTAssertEqual(
            PipelineCommand.parse(TaskSendResponse.self, output: bad, code: 1), .failure(CommandFailure("no team")))
    }

    func testPluginArguments() {
        XCTAssertEqual(Plugins.listArguments, ["plugins", "list", "--json"])
        XCTAssertEqual(
            Plugins.enableArguments(name: "linear", hash: "abc"), ["plugins", "enable", "linear", "--hash", "abc"])
        XCTAssertEqual(Plugins.disableArguments(name: "linear"), ["plugins", "disable", "linear"])
        XCTAssertEqual(
            Plugins.configArguments(name: "linear", key: "K", unset: false), ["plugins", "config", "linear", "K"])
        XCTAssertEqual(
            Plugins.configArguments(name: "linear", key: "K", unset: true),
            ["plugins", "config", "linear", "K", "--unset"])
    }

    static let list = oneLine(
        #"""
        {"ok": true, "sdk": true, "invalid": [{"dir": "broken", "error": "bad manifest"}], "plugins": [
          {"name": "linear", "version": "1.0.0", "description": "Send tasks to Linear", "status": "enabled", "hash": "h1",
           "scopes": ["tasks"],
           "servers": [{"name": "s", "kind": "stdio", "command": "uv run --script /abs/server.py", "url": null}],
           "hooks": [{"event": "task.send", "index": 0, "kind": "mcp_tool", "label": "Linear", "server": "s", "tool": "create", "command": null}],
           "user_config": [{"key": "LINEAR_API_KEY", "type": "string", "title": "API key", "description": "d", "sensitive": true,
                            "required": true, "value": null, "set": true}],
           "last_error": null},
          {"name": "crm", "version": "0.2.0", "description": "CRM", "status": "disabled", "hash": "h2", "scopes": ["tasks"],
           "servers": [], "hooks": [{"event": "task.send", "index": 0, "kind": "command", "label": "CRM", "server": null, "tool": null, "command": "crm-send"}],
           "user_config": [], "last_error": null},
          {"name": "weather", "version": "0.1.0", "description": "Weather cards", "status": "needs_approval", "hash": "h3",
           "scopes": ["segments", "summary"],
           "servers": [{"name": "api", "kind": "http", "command": null, "url": "https://api.example.test/mcp", "env": [], "headers": ["Authorization"]},
                       {"name": "loc", "kind": "stdio", "command": "uv run --script /abs/weather.py", "url": null, "env": ["REGION", "TOKEN"], "headers": []}],
           "hooks": [{"event": "live.segments", "index": 0, "kind": "mcp_tool", "label": null, "server": "api", "tool": "lookup", "input": "{\n  \"city\": \"{{match}}\"\n}", "match": "weather in \\w+", "command": null, "env": []},
                     {"event": "meeting.processed", "index": 1, "kind": "command", "label": null, "server": null, "tool": null, "command": "weather-post", "env": ["TOKEN"]}],
           "user_config": [], "last_error": {"event": "live.segments", "error": "timeout", "at": "2026-12-03T10:00:00+01:00"}}
        ]}
        """#)

    private func plugins() throws -> PluginsResponse {
        try PipelineCommand.parse(PluginsResponse.self, output: Self.list, code: 0).get()
    }

    func testPluginsListDecoding() throws {
        let response = try plugins()
        XCTAssertTrue(response.sdk)
        XCTAssertEqual(response.invalid, [InvalidPlugin(dir: "broken", error: "bad manifest")])
        XCTAssertEqual(response.plugins.map(\.status), [.enabled, .disabled, .needsApproval])
        XCTAssertEqual(response.plugins.map(\.id), ["linear", "crm", "weather"])
        let linear = response.plugins[0]
        XCTAssertEqual(linear.hooks[0].label, "Linear")
        XCTAssertEqual(linear.userConfig[0].key, "LINEAR_API_KEY")
        XCTAssertTrue(linear.userConfig[0].sensitive)
        XCTAssertNil(linear.userConfig[0].value)
        XCTAssertEqual(
            response.plugins[2].lastError,
            PluginLastError(event: "live.segments", error: "timeout", at: "2026-12-03T10:00:00+01:00"))
    }

    func testConfigValuesThatAreNotTextStillDecode() throws {
        let output = oneLine(
            #"""
            {"ok": true, "sdk": true, "invalid": [], "plugins": [
              {"name": "typed", "version": "1", "description": "", "status": "enabled", "hash": "h", "scopes": [],
               "servers": [], "hooks": [], "last_error": null,
               "user_config": [
                 {"key": "LIMIT", "type": "number", "title": "Limit", "description": "", "sensitive": false, "required": false, "value": 5, "set": true},
                 {"key": "RATIO", "type": "number", "title": "Ratio", "description": "", "sensitive": false, "required": false, "value": 0.5, "set": true},
                 {"key": "DRY", "type": "boolean", "title": "Dry run", "description": "", "sensitive": false, "required": false, "value": true, "set": true},
                 {"key": "MODE", "type": "string", "title": "Mode", "description": "", "sensitive": false, "required": false, "value": "fast", "set": true}]}
            ]}
            """#)
        let response = try PipelineCommand.parse(PluginsResponse.self, output: output, code: 0).get()
        XCTAssertEqual(response.plugins[0].userConfig.map(\.key), ["LIMIT", "RATIO", "DRY", "MODE"])
        XCTAssertEqual(response.plugins[0].userConfig.map(\.value), ["5", "0.5", "true", "fast"])
    }

    func testMalformedPluginEntryIsSkippedNotTheWholeList() throws {
        let output = oneLine(
            #"""
            {"ok": true, "sdk": true, "invalid": [{"dir": 3}, {"dir": "broken", "error": "bad manifest"}], "plugins": [
              {"version": "1", "description": "no name"},
              {"name": "bad-hooks", "hooks": [{"event": "task.send", "index": "zero", "kind": "command"}]},
              "not an object",
              {"name": "good", "version": "1", "description": "", "status": "enabled", "hash": "h", "scopes": [],
               "servers": [], "hooks": [], "user_config": [], "last_error": null}
            ]}
            """#)
        let response = try PipelineCommand.parse(PluginsResponse.self, output: output, code: 0).get()
        XCTAssertEqual(response.plugins.map(\.id), ["good"])
        XCTAssertEqual(response.invalid, [InvalidPlugin(dir: "broken", error: "bad manifest")])
    }

    func testTaskActionsOnlyFromEnabledPlugins() throws {
        XCTAssertEqual(
            Plugins.taskActions(try plugins().plugins), [TaskSendAction(plugin: "linear", hook: 0, label: "Linear")])
    }

    func testTaskActionLabelFallsBackToPluginName() throws {
        let output =
            #"{"ok": true, "sdk": true, "invalid": [], "plugins": [{"name": "crm", "version": "1", "description": "", "status": "enabled", "hash": "h", "scopes": [], "servers": [], "hooks": [{"event": "task.send", "index": 1, "kind": "command", "label": null, "command": "x"}], "user_config": [], "last_error": null}]}"#
        let response = try PipelineCommand.parse(PluginsResponse.self, output: output, code: 0).get()
        XCTAssertEqual(Plugins.taskActions(response.plugins), [TaskSendAction(plugin: "crm", hook: 1, label: "crm")])
    }

    func testApprovalLinesOrder() throws {
        let weather = try plugins().plugins[2]
        XCTAssertEqual(
            Plugins.approvalLines(weather),
            [
                ApprovalLine(title: "Ejecuta", detail: "uv run --script /abs/weather.py"),
                ApprovalLine(title: "Ejecuta", detail: "weather-post"),
                ApprovalLine(title: "Se conecta a", detail: "https://api.example.test/mcp"),
                ApprovalLine(title: "Recibe estas variables de entorno", detail: "REGION, TOKEN"),
                ApprovalLine(title: "Envía estas cabeceras", detail: "Authorization"),
                ApprovalLine(title: "Llama a", detail: "lookup\n{\n  \"city\": \"{{match}}\"\n}"),
                ApprovalLine(title: "Cuando alguien dice", detail: #"weather in \w+"#),
                ApprovalLine(
                    title: "Recibe", detail: "Lo que se está diciendo, mientras grabas\nEl resumen de la reunión",
                    isCode: false),
                ApprovalLine(
                    title: "Cuándo", detail: "Cada pocos segundos mientras grabas\nCuando una reunión se ha procesado",
                    isCode: false),
            ])
    }

    func testApprovalLinesOfAListWithoutTheNewerFields() throws {
        XCTAssertEqual(
            Plugins.approvalLines(try plugins().plugins[1]),
            [
                ApprovalLine(title: "Ejecuta", detail: "crm-send"),
                ApprovalLine(title: "Recibe", detail: "Las tareas de la reunión", isCode: false),
                ApprovalLine(title: "Cuándo", detail: "Cuando envías tareas desde la pestaña Resumen", isCode: false),
            ])
    }

    func testEveryScopeAndEventHasItsWords() {
        for scope in ["meeting.meta", "summary", "tasks", "notes", "transcript", "segments"] {
            XCTAssertNotEqual(PluginWords.scope(scope).text, scope)
        }
        for event in ["meeting.processed", "meeting.send", "task.send", "live.segments", "brief.daily"] {
            XCTAssertNotEqual(PluginWords.event(event).text, event)
        }
        XCTAssertEqual(PluginWords.event("new.event").text, "new.event")
        XCTAssertEqual(PluginWords.scope("new.scope").text, "new.scope")
    }
}
