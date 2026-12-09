import SwiftUI
import TacitoCore

struct PluginAck: Decodable {}

struct PluginsSection: View {
    @ObservedObject var model: MainModel

    var body: some View {
        Section(L10n.text("Plugins")) {
            if !model.pluginsSDK {
                Label(
                    L10n.text(
                        "The MCP SDK is missing: run `uv sync --project pipeline` and point `python` at the environment's"
                    ),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption).foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }
            ForEach([model.pluginsError, model.pluginsChangeError].filter { !$0.isEmpty }, id: \.self) { message in
                Text(message).font(.caption).foregroundStyle(Color.pinkText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.plugins.isEmpty && model.invalidPlugins.isEmpty {
                Text(L10n.text("No plugins in ~/.config/tacito/plugins")).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.plugins) { PluginRow(model: model, plugin: $0) }
            ForEach(model.invalidPlugins, id: \.dir) { invalid in
                VStack(alignment: .leading, spacing: 1) {
                    Text(invalid.dir).font(.caption.weight(.medium))
                    Text(L10n.text("Invalid plugin: %@", invalid.error)).font(.caption)
                }
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PluginRow: View {
    @ObservedObject var model: MainModel
    let plugin: PluginInfo

    private var reviewing: Bool { model.reviewing == plugin.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(plugin.name).font(.text(13.5, .semibold))
                        if !plugin.version.isEmpty { Text(plugin.version).font(.caption).foregroundStyle(.secondary) }
                    }
                    if !plugin.description.isEmpty {
                        Text(plugin.description).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Toggle("", isOn: Binding(get: { plugin.status == .enabled }, set: { toggle($0) })).labelsHidden()
            }
            Text(summary).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if plugin.status == .needsApproval {
                Text(L10n.text("Changed: review and approve again")).font(.caption.weight(.medium)).foregroundStyle(
                    Color.pinkText)
            }
            if reviewing { approval }
            if plugin.status == .enabled || reviewing {
                ForEach(plugin.userConfig, id: \.key) { PluginConfigRow(model: model, plugin: plugin.name, field: $0) }
            }
            if let lastError = plugin.lastError {
                Text(L10n.text("Last error (%@): %@", lastError.event, lastError.error)).font(.caption).foregroundStyle(
                    Color.pinkText
                )
                .lineLimit(4).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    private func toggle(_ enabled: Bool) {
        if enabled {
            model.reviewing = plugin.name
        } else {
            if reviewing { model.reviewing = nil }
            if plugin.status == .enabled { model.disablePlugin(plugin.name) }
        }
    }

    private var summary: String {
        var parts: [String] = []
        if !plugin.servers.isEmpty {
            parts.append(L10n.text("Servers: ") + plugin.servers.map(\.name).joined(separator: ", "))
        }
        if !plugin.scopes.isEmpty { parts.append(L10n.text("Receives: ") + plugin.scopes.joined(separator: ", ")) }
        let events = plugin.hooks.map(\.event).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        if !events.isEmpty { parts.append(L10n.text("Events: ") + events.joined(separator: ", ")) }
        return parts.isEmpty ? L10n.text("No servers or events") : parts.joined(separator: " · ")
    }

    private var approval: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("Before enabling, this is what it will do")).font(.caption.weight(.semibold))
            ForEach(Array(Plugins.approvalLines(plugin).enumerated()), id: \.offset) { _, line in
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.title).font(.caption).foregroundStyle(.secondary)
                    Text(line.detail).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(L10n.text("This plugin runs as your user and can do whatever you can. Tácito does not isolate it."))
                .font(.caption.weight(.medium)).foregroundStyle(Color.pinkText)
                .fixedSize(horizontal: false, vertical: true)
            Text(L10n.text("The approval covers plugin.json and mcp.json, not the scripts they launch."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L10n.text("Cancel")) { model.reviewing = nil }
                Button(L10n.text("Enable")) {
                    model.reviewing = nil
                    model.enablePlugin(plugin)
                }.buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.soft))
    }
}

private struct PluginConfigRow: View {
    @ObservedObject var model: MainModel
    let plugin: String
    let field: PluginConfigField
    @State private var text = ""
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(field.title).font(.caption).frame(width: 110, alignment: .leading)
                if field.sensitive {
                    SecureField(text: $text, prompt: Text(field.set ? L10n.text("Saved") : "")) { EmptyView() }
                        .onSubmit(save)
                } else {
                    TextField(text: $text) { EmptyView() }.onSubmit(save)
                }
            }
            .labelsHidden().textFieldStyle(.roundedBorder).controlSize(.small)
            HStack(spacing: 6) {
                if !field.description.isEmpty {
                    Text(field.description).font(.caption2).foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if field.set { deleteControl }
            }
        }
        .onAppear { if !field.sensitive { text = field.value ?? "" } }
        .onChange(of: field.value) { _, newValue in if !field.sensitive { text = newValue ?? "" } }
    }

    @ViewBuilder private var deleteControl: some View {
        if confirmingDelete {
            Text(L10n.text("Delete?")).font(.caption2).foregroundStyle(Color.pinkText)
            Button(L10n.text("Yes")) {
                confirmingDelete = false
                model.setPluginConfig(plugin, field.key, nil)
            }.controlSize(.mini)
            Button(L10n.text("No")) { confirmingDelete = false }.controlSize(.mini)
        } else {
            Button(L10n.text("Delete")) {
                if field.sensitive { confirmingDelete = true } else { model.setPluginConfig(plugin, field.key, nil) }
            }
            .controlSize(.mini)
        }
    }

    private func save() {
        guard let value = Plugins.configValue(text, sensitive: field.sensitive) else { return }
        model.setPluginConfig(plugin, field.key, value)
        if field.sensitive { text = "" }
    }
}
