import XCTest

@testable import TacitoCore

final class SettingsTests: XCTestCase {
    private let snapshot = #"""
        {"ok": true, "settings": {"me": "Sam", "language": "es", "engine": "parakeet",
         "engines": ["whisper_cpp", "parakeet"], "voices_enabled": false, "summary_enabled": true,
         "summary_structured": false, "email_style": null, "my_email": "sam@acme.example",
         "llm": {"provider": "openai-compatible", "providers": ["claude-code", "anthropic", "openai-compatible"],
                 "models": {"default": "llama3.1", "summary": null, "after": null, "email": "qwen", "live": null, "brief": null},
                 "effective": {"summary": "llama3.1", "after": "llama3.1", "email": "qwen", "live": "llama3.1", "brief": null},
                 "anthropic": {"base_url": "https://api.anthropic.com", "key_set": true},
                 "openai_compatible": {"base_url": "http://localhost:11434/v1/", "key_set": false, "key_required": false},
                 "claude_code": {"found": false, "path": null}}}}
        """#

    func testTheSnapshotDecodes() throws {
        let settings = try PipelineCommand.parse(SettingsResponse.self, output: oneLine(snapshot), code: 0).get()
            .settings
        XCTAssertEqual(settings.me, "Sam")
        XCTAssertEqual(settings.engine, "parakeet")
        XCTAssertFalse(settings.voicesEnabled)
        XCTAssertFalse(settings.summaryStructured)
        XCTAssertNil(settings.emailStyle)
        XCTAssertEqual(settings.llm.model("default"), "llama3.1")
        XCTAssertNil(settings.llm.model("summary"))
        XCTAssertNil(settings.llm.model("unknown"))
        XCTAssertEqual(settings.llm.effectiveModel("email"), "qwen")
        XCTAssertNil(settings.llm.effectiveModel("brief"))
        XCTAssertTrue(settings.llm.anthropic.keySet)
        XCTAssertFalse(settings.llm.openaiCompatible.keyRequired)
        XCTAssertFalse(settings.llm.claudeCode.found)
        XCTAssertEqual(ProviderPreset.current(settings.llm).id, "ollama")
    }

    func testAMinimalSnapshotFallsBackToDefaults() throws {
        let settings = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"llm": {"provider": "anthropic"}}"#.utf8))
        XCTAssertEqual(settings.language, "en")
        XCTAssertTrue(settings.voicesEnabled)
        XCTAssertEqual(ProviderPreset.current(settings.llm).id, "anthropic")
        XCTAssertFalse(settings.llm.claudeCode.found)
        XCTAssertTrue(settings.llm.anthropic.keyRequired)
    }

    private func llm(_ provider: String, base: String) -> LLMSettings {
        LLMSettings(
            provider: provider, models: [:], effective: [:], anthropic: ProviderEndpoint(baseURL: "", keySet: false),
            openaiCompatible: ProviderEndpoint(baseURL: base, keySet: false, keyRequired: false),
            claudeCode: ClaudeCodeStatus(found: true, path: "/bin/claude"))
    }

    func testPresetsAreRecognisedByProviderAndAddress() {
        XCTAssertEqual(ProviderPreset.current(llm("claude-code", base: "")).id, "claude-code")
        XCTAssertEqual(ProviderPreset.current(llm("openai-compatible", base: "https://api.openai.com/v1")).id, "openai")
        XCTAssertEqual(
            ProviderPreset.current(llm("openai-compatible", base: "https://openrouter.ai/api/v1")).id, "openrouter")
        XCTAssertEqual(
            ProviderPreset.current(llm("openai-compatible", base: "http://localhost:1234/v1")).id, "lmstudio")
        XCTAssertEqual(ProviderPreset.current(llm("openai-compatible", base: "http://10.0.0.2:8000/v1")).id, "custom")
        XCTAssertEqual(ProviderPreset.all.filter { $0.place == .local }.map(\.id), ["ollama", "lmstudio"])
    }

    func testOnlyAFreeLocalServerGetsAModelWithoutAsking() {
        let offered = ModelList(
            provider: "openai-compatible", models: ["llama3.1", "qwen3"], suggested: "llama3.1", error: nil)
        let local = llm("openai-compatible", base: "http://localhost:11434/v1")
        let paid = llm("openai-compatible", base: "https://api.openai.com/v1")
        XCTAssertTrue(local.needsModel)
        XCTAssertEqual(offered.firstModel(for: local), "llama3.1")
        XCTAssertNil(offered.firstModel(for: paid))
        var chosen = local
        chosen.effective = ["summary": "qwen3"]
        XCTAssertFalse(chosen.needsModel)
        XCTAssertNil(offered.firstModel(for: chosen))
    }

    func testSetArgumentsCarryAJSONValue() {
        XCTAssertEqual(SettingsCommand.set("me", json: "Sam \"S\""), ["settings", "set", "me", #""Sam \"S\"""#])
        XCTAssertEqual(
            SettingsCommand.set("voices.enabled", json: false), ["settings", "set", "voices.enabled", "false"])
        XCTAssertEqual(
            SettingsCommand.set("llm.models.email", json: nil), ["settings", "set", "llm.models.email", "null"])
        XCTAssertEqual(SettingsCommand.set("engine", json: "parakeet")?.last, #""parakeet""#)
    }

    func testOtherArguments() {
        XCTAssertEqual(SettingsCommand.secret("anthropic", unset: false), ["settings", "secret", "anthropic"])
        XCTAssertEqual(
            SettingsCommand.secret("openai-compatible", unset: true),
            ["settings", "secret", "openai-compatible", "--unset"])
        XCTAssertEqual(
            SettingsCommand.models(provider: "claude-code", baseURL: nil), ["models", "--provider", "claude-code"])
        XCTAssertEqual(
            SettingsCommand.models(provider: "openai-compatible", baseURL: "http://x/v1"),
            ["models", "--provider", "openai-compatible", "--base-url", "http://x/v1"])
        XCTAssertEqual(SettingsCommand.usage(days: 30), ["usage", "--days", "30"])
        XCTAssertEqual(PluginCatalog.install("linear"), ["plugins", "install", "linear"])
        XCTAssertEqual(PluginCatalog.uninstall("linear"), ["plugins", "uninstall", "linear"])
        XCTAssertEqual(PluginCatalog.arguments(), ["plugins", "catalog", "--json"])
    }

    func testUsageDecodesAndFormats() throws {
        let report = try PipelineCommand.parse(
            UsageReport.self,
            output: oneLine(
                #"""
                {"ok": true, "since": "2026-11-11T00:00:00", "calls": 3,
                 "by_role": {"summary": {"calls": 2, "input_tokens": 1200, "output_tokens": 300, "cost_usd": 0.01, "seconds": 9.5},
                             "live": {"calls": 1, "input_tokens": null, "output_tokens": null, "cost_usd": null}},
                 "by_provider": {"claude-code": {"calls": 3}}, "total": {"calls": 3, "input_tokens": 1200}}
                """#), code: 0
        ).get()
        XCTAssertEqual(report.byRole["summary"]?.inputTokens, 1200)
        XCTAssertNil(report.byRole["live"]?.costUSD)
        XCTAssertEqual(report.byProvider["claude-code"]?.calls, 3)
        XCTAssertEqual(report.total.calls, 3)
        let bare = try JSONDecoder().decode(UsageReport.self, from: Data(#"{"calls": 4}"#.utf8))
        XCTAssertEqual(bare.total.calls, 4)
        XCTAssertEqual(UsageFormat.tokens(950), "950")
        XCTAssertEqual(UsageFormat.tokens(12_340), "12.3k")
        XCTAssertEqual(UsageFormat.tokens(2_500_000), "2.5M")
        XCTAssertEqual(UsageFormat.dollars(0.814), "$0.81")
    }

    func testTestAndModelsDecode() throws {
        let test = try PipelineCommand.parse(
            LLMTest.self, output: #"{"ok": true, "working": false, "detail": "no key", "seconds": 0.2}"#, code: 0
        ).get()
        XCTAssertEqual(test, LLMTest(working: false, detail: "no key", seconds: 0.2))
        let models = try PipelineCommand.parse(
            ModelList.self,
            output:
                #"{"ok": true, "provider": "claude-code", "models": ["haiku", "sonnet"], "suggested": "haiku", "error": null}"#,
            code: 0
        ).get()
        XCTAssertEqual(
            models, ModelList(provider: "claude-code", models: ["haiku", "sonnet"], suggested: "haiku", error: nil))
    }
}

final class PluginCatalogTests: XCTestCase {
    private let catalog = #"""
        {"ok": true, "dir": "/repo/plugins", "plugins": [
          {"name": "apple-notes", "version": "0.1.0", "description": "Creates notes", "display_name": "Apple Notes",
           "summary": "One note per meeting", "category": "notes", "author": "Tácito", "symbol": "note.text",
           "tint": "#F5B700", "readme": "# Apple Notes\n\nIt writes.\n\n```\nuv run x\n```\n", "scopes": ["summary"],
           "events": ["meeting.processed"], "installed": false},
          {"name": "linear", "version": "0.2.0", "description": "Sends tasks", "display_name": "Linear",
           "summary": "Tasks to Linear", "symbol": "checklist", "tint": "bad", "scopes": ["tasks"],
           "events": ["task.send"], "installed": true},
          {"broken": true}]}
        """#

    private let installed = #"""
        {"ok": true, "sdk": true, "invalid": [], "plugins": [
          {"name": "linear", "version": "0.2.0", "description": "Sends tasks", "status": "enabled", "hash": "h",
           "scopes": ["tasks"], "hooks": [{"event": "task.send", "index": 0, "kind": "mcp_tool"},
                                          {"event": "task.send", "index": 1, "kind": "mcp_tool"}],
           "source": "bundled", "dir": "/home/plugins/linear"},
          {"name": "mine", "version": "1.0.0", "description": "Mine", "status": "disabled", "hash": "h2",
           "display_name": "My plugin", "icon": "/home/plugins/mine/icon.png", "source": "custom",
           "dir": "/home/plugins/mine"}]}
        """#

    func testTheCatalogDecodesAndSkipsBrokenItems() throws {
        let response = try PipelineCommand.parse(CatalogResponse.self, output: oneLine(catalog), code: 0).get()
        XCTAssertEqual(response.dir, "/repo/plugins")
        XCTAssertEqual(response.plugins.map(\.name), ["apple-notes", "linear"])
        let notes = response.plugins[0]
        XCTAssertEqual(notes.display.name, "Apple Notes")
        XCTAssertEqual(notes.display.tint, "#F5B700")
        XCTAssertTrue(notes.display.bundled)
        XCTAssertEqual(notes.events, ["meeting.processed"])
        XCTAssertNil(response.plugins[1].display.tint)
    }

    func testInstalledPluginsCarryTheirDisplay() throws {
        let plugins = try PipelineCommand.parse(PluginsResponse.self, output: oneLine(installed), code: 0).get().plugins
        XCTAssertEqual(plugins[0].display.name, "linear")
        XCTAssertEqual(plugins[0].display.summary, "Sends tasks")
        XCTAssertTrue(plugins[0].display.bundled)
        XCTAssertEqual(plugins[1].display.name, "My plugin")
        XCTAssertEqual(plugins[1].display.icon, "/home/plugins/mine/icon.png")
        XCTAssertFalse(plugins[1].display.bundled)
        XCTAssertEqual(plugins[1].display.dir, "/home/plugins/mine")
    }

    func testAPluginWithTheNameOfABundledOneIsNotShownAsBundled() throws {
        let bundled = try PipelineCommand.parse(CatalogResponse.self, output: oneLine(catalog), code: 0).get().plugins
        let impostor = installed.replacingOccurrences(
            of: #""source": "bundled""#, with: #""source": "custom", "modified": true"#)
        let plugins = try PipelineCommand.parse(PluginsResponse.self, output: oneLine(impostor), code: 0).get().plugins
        let display = PluginEntry.merge(installed: plugins, catalog: bundled)[0].display
        XCTAssertEqual([display.bundled, display.modified], [false, true])
        XCTAssertEqual([display.name, display.author], ["linear", nil])
        XCTAssertNotEqual(
            PluginEntry.uninstallWarning(modified: true), PluginEntry.uninstallWarning(modified: false))
    }

    func testMergeKeepsInstalledFirstAndTakesNothingFromTheCatalog() throws {
        let catalogPlugins = try PipelineCommand.parse(CatalogResponse.self, output: oneLine(catalog), code: 0).get()
            .plugins
        let plugins = try PipelineCommand.parse(PluginsResponse.self, output: oneLine(installed), code: 0).get().plugins
        let entries = PluginEntry.merge(installed: plugins, catalog: catalogPlugins)
        XCTAssertEqual(entries.map(\.name), ["linear", "mine", "apple-notes"])
        XCTAssertEqual(entries[0].display, plugins[0].display)
        XCTAssertEqual(entries[0].events, ["task.send"])
        XCTAssertNotNil(entries[0].installed)
        XCTAssertEqual(entries[1].display.name, "My plugin")
        XCTAssertNil(entries[2].installed)
        XCTAssertEqual(entries[2].events, ["meeting.processed"])
    }

    func testTheReadmeLosesItsTitleAndItsFences() {
        XCTAssertEqual(
            PluginCatalog.readmeBody("# Title\n\nIt writes.\n\n```\nuv run x\n```\n"), "It writes.\n\n    uv run x")
        XCTAssertNil(PluginCatalog.readmeBody("# Only a title\n"))
        XCTAssertNil(PluginCatalog.readmeBody(nil))
    }

    func testTints() {
        XCTAssertTrue(PluginDisplay.isTint("#0A84FF"))
        XCTAssertFalse(PluginDisplay.isTint("0A84FF"))
        XCTAssertFalse(PluginDisplay.isTint("#0A84FG"))
        let rgb = PluginDisplay.rgb("#FF8000")
        XCTAssertEqual(rgb?.red, 1)
        XCTAssertEqual(rgb?.green ?? 0, 128.0 / 255, accuracy: 0.001)
        XCTAssertEqual(rgb?.blue, 0)
        XCTAssertNil(PluginDisplay.rgb(nil))
    }
}
