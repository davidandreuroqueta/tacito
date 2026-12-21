import SwiftUI
import TacitoCore

struct PluginAck: Decodable {}

struct PluginApproval: View {
    @ObservedObject var model: MainModel
    let plugin: PluginInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield").font(.system(size: 15)).foregroundStyle(Color.ink)
                Text(L10n.text("Before enabling, this is what it will do")).font(.text(14, .medium))
                    .foregroundStyle(Color.ink)
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(Plugins.approvalLines(plugin).enumerated()), id: \.offset) { _, line in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(line.title).font(.text(12)).foregroundStyle(Color.secondary)
                        Text(line.detail).font(line.isCode ? .system(size: 12, design: .monospaced) : .text(12.5))
                            .foregroundStyle(Color.ink)
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.chip))
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(
                    Color.pinkText)
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        L10n.text(
                            "This plugin runs as your user and can do whatever you can. Tácito does not isolate it.")
                    )
                    .font(.text(12.5, .medium)).foregroundStyle(Color.pinkText)
                    Text(L10n.text("The approval covers every file of the plugin. If one changes, it asks you again."))
                        .font(.text(12)).foregroundStyle(Color.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer()
                PillButton(title: L10n.text("Cancel")) { model.reviewing = nil }
                PillButton(title: L10n.text("Enable"), symbol: "checkmark", filled: true) {
                    model.reviewing = nil
                    model.enablePlugin(plugin)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hairline))
    }
}

struct PluginConfigRow: View {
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
