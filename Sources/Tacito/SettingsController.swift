import AppKit
import Combine
import Foundation
import TacitoCore

struct InstallResponse: Decodable {}

@MainActor
final class SettingsController {
    private let commands: PipelineCommands
    private let model: SettingsModel
    private var waiting: AnyCancellable?
    var pluginsChanged: () -> Void = {}
    var configChanged: () -> Void = {}

    init(commands: PipelineCommands, model: SettingsModel) {
        self.commands = commands
        self.model = model
        model.onLoad = { [weak self] in self?.load() }
        model.onSet = { [weak self] key, value in
            self?.set(key, value) { if key.hasSuffix(".base_url") { self?.listModels() } }
        }
        model.onSecret = { [weak self] provider, value in self?.secret(provider, value) }
        model.onPreset = { [weak self] preset in self?.apply(preset) }
        model.onTest = { [weak self] in self?.saveThenTest() }
        model.onModels = { [weak self] in self?.listModels() }
        model.onUsage = { [weak self] in self?.loadUsage() }
        model.onCatalog = { [weak self] in self?.loadCatalog() }
        model.onInstall = { [weak self] name in self?.plugin(name, PluginCatalog.install(name)) }
        model.onUninstall = { [weak self] name in self?.plugin(name, PluginCatalog.uninstall(name)) }
        model.onShowFolder = { path in NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
        model.onOpenURL = { NSWorkspace.shared.open($0) }
    }

    func load() {
        commands.decoded(SettingsResponse.self, "settings get", SettingsCommand.get, queue: .read, timeout: 30) {
            [weak self] result in self?.apply(result, key: nil)
        }
    }

    private func set(_ key: String, _ value: Any?, then next: (() -> Void)? = nil) {
        guard let arguments = SettingsCommand.set(key, json: value) else { return }
        model.saving.insert(key)
        commands.decoded(SettingsResponse.self, "settings set", arguments, queue: .read, timeout: 30) {
            [weak self] result in
            self?.apply(result, key: key)
            if case .success = result { next?() }
        }
    }

    private func secret(_ provider: String, _ value: String?) {
        let key = "secret-\(provider)"
        model.saving.insert(key)
        commands.run(
            "settings secret", SettingsCommand.secret(provider, unset: value == nil), queue: .read, timeout: 30,
            input: value.map { Data(($0 + "\n").utf8) },
            interpret: { PipelineCommand.parse(SettingsResponse.self, output: $0.output, code: $0.code) },
            then: { [weak self] result in
                self?.apply(result, key: key)
                if case .success = result { self?.listModels() }
            })
    }

    private func apply(_ preset: ProviderPreset) {
        model.test = nil
        model.models = nil
        let provider = { [weak self] in
            self?.set("llm.provider", preset.provider) { self?.listModels() }
        }
        if let base = preset.baseURL, preset.provider == "openai-compatible" {
            set("llm.openai_compatible.base_url", base) { provider() }
        } else {
            provider()
        }
    }

    private func apply(_ result: Result<SettingsResponse, CommandFailure>, key: String?) {
        if let key { model.saving.remove(key) }
        switch result {
        case .success(let response):
            if model.snapshot != response.settings {
                model.snapshot = response.settings
                if key != nil { configChanged() }
            }
            model.error = ""
        case .failure(let failure):
            model.error =
                key == nil
                ? L10n.text("I could not read the settings: %@", failure.message)
                : L10n.text("I could not save it: %@", failure.message)
        }
    }

    private func saveThenTest() {
        model.testing = true
        model.test = nil
        model.error = ""
        NotificationCenter.default.post(name: .saveFields, object: nil)
        whenSaved { [weak self] in
            guard let self else { return }
            guard self.model.error.isEmpty else {
                self.model.testing = false
                self.model.test = LLMTest(working: false, detail: self.model.error, seconds: 0)
                return
            }
            self.testModel()
        }
    }

    private func whenSaved(_ act: @escaping () -> Void) {
        let idle = model.$saving.combineLatest(model.$loadingModels).first { $0.isEmpty && !$1 }
        waiting = idle.receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            if self.model.saving.isEmpty && !self.model.loadingModels { act() } else { self.whenSaved(act) }
        }
    }

    private func testModel() {
        commands.decoded(LLMTest.self, "settings test-llm", SettingsCommand.test, queue: .ask, timeout: 90) {
            [weak self] result in
            guard let self else { return }
            self.model.testing = false
            switch result {
            case .success(let test): self.model.test = test
            case .failure(let failure): self.model.test = LLMTest(working: false, detail: failure.message, seconds: 0)
            }
            self.loadUsage()
        }
    }

    private func listModels() {
        guard let llm = model.llm else { return }
        model.loadingModels = true
        let asked = SettingsCommand.models(for: llm)
        commands.decoded(ModelList.self, "models", asked, queue: .ask, timeout: 30) { [weak self] result in
            guard let self, let now = self.model.llm else { return }
            guard SettingsCommand.models(for: now) == asked else { return self.listModels() }
            self.model.loadingModels = false
            switch result {
            case .success(let list):
                self.model.models = list
                if let first = list.firstModel(for: now) { self.set("llm.models.default", first) }
            case .failure(let failure):
                self.model.models = ModelList(
                    provider: llm.provider, models: [], suggested: nil, error: failure.message)
            }
        }
    }

    private func loadUsage() {
        commands.decoded(UsageReport.self, "usage", SettingsCommand.usage(days: 30), queue: .read, timeout: 30) {
            [weak self] result in
            if case .success(let report) = result { self?.model.usage = report }
        }
    }

    private func loadCatalog() {
        commands.decoded(CatalogResponse.self, "plugins catalog", PluginCatalog.arguments(), queue: .read, timeout: 30)
        { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let response):
                self.model.catalog = response.plugins
                self.model.catalogError = ""
            case .failure(let failure):
                self.model.catalogError = L10n.text("I could not read the bundled plugins: %@", failure.message)
            }
        }
    }

    private func plugin(_ name: String, _ arguments: [String]) {
        model.busyPlugins.insert(name)
        model.changeError = ""
        commands.decoded(InstallResponse.self, "plugins", arguments, queue: .read, timeout: 60) {
            [weak self] result in
            guard let self else { return }
            self.model.busyPlugins.remove(name)
            if case .failure(let failure) = result {
                self.model.changeError = L10n.text("The plugin could not be changed: %@", failure.message)
            }
            self.loadCatalog()
            self.pluginsChanged()
        }
    }
}
