import Foundation
import TacitoCore

@MainActor
struct PluginsCoordinator {
    let commands: PipelineCommands
    let main: MainModel
    let notebook: Notebook

    func refresh() {
        commands.decoded(
            PluginsResponse.self, "plugins list", Plugins.listArguments, queue: .read, timeout: PipelineBudget.plugins
        ) { [main, notebook] listed in
            switch listed {
            case .success(let response):
                if main.plugins != response.plugins { main.plugins = response.plugins }
                if main.invalidPlugins != response.invalid { main.invalidPlugins = response.invalid }
                if main.pluginsSDK != response.sdk { main.pluginsSDK = response.sdk }
                if !main.pluginsError.isEmpty { main.pluginsError = "" }
                let actions = Plugins.taskActions(response.plugins)
                if actions != notebook.model.taskActions { notebook.model.taskActions = actions }
            case .failure(let failure):
                main.pluginsError = L10n.text("I could not read the plugins: %@", failure.message)
            }
        }
    }

    func enable(_ plugin: PluginInfo) {
        change("plugins enable", Plugins.enableArguments(name: plugin.name, hash: plugin.hash))
    }

    func disable(_ name: String) { change("plugins disable", Plugins.disableArguments(name: name)) }

    func setConfig(name: String, key: String, value: String?) {
        let arguments = Plugins.configArguments(name: name, key: key, unset: value == nil)
        commands.run(
            "plugins config", arguments, queue: .read, timeout: PipelineBudget.plugins,
            input: value.map { Data(($0 + "\n").utf8) },
            interpret: { PipelineCommand.parse(PluginAck.self, output: $0.output, code: $0.code) },
            then: { saved in
                report(saved, L10n.text("The value could not be saved"))
                refresh()
            })
    }

    private func change(_ name: String, _ arguments: [String]) {
        commands.decoded(PluginAck.self, name, arguments, queue: .read, timeout: PipelineBudget.plugins) { changed in
            report(changed, L10n.text("The plugin could not be changed"))
            refresh()
        }
    }

    private func report(_ result: Result<PluginAck, CommandFailure>, _ prefix: String) {
        switch result {
        case .success: if !main.pluginsChangeError.isEmpty { main.pluginsChangeError = "" }
        case .failure(let failure): main.pluginsChangeError = "\(prefix): \(failure.message)"
        }
    }
}
