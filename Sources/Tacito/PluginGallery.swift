import AppKit
import SwiftUI
import TacitoCore

enum PluginFilter: String, CaseIterable {
    case all, installed, bundled, custom

    var title: String {
        switch self {
        case .all: return L10n.text("All")
        case .installed: return L10n.text("Installed")
        case .bundled: return L10n.text("From Tácito")
        case .custom: return L10n.text("Custom")
        }
    }

    func keeps(_ entry: PluginEntry) -> Bool {
        switch self {
        case .all: return true
        case .installed: return entry.installed != nil
        case .bundled: return entry.display.bundled
        case .custom: return !entry.display.bundled
        }
    }
}

struct PluginGallery: View {
    @ObservedObject var main: MainModel
    @ObservedObject var model: SettingsModel
    @State private var filter: PluginFilter = .all

    var body: some View {
        let entries = PluginEntry.merge(installed: main.plugins, catalog: model.catalog)
        VStack(alignment: .leading, spacing: 20) {
            SettingsHeading(
                title: SettingsPage.plugins.title,
                subtitle: L10n.text(
                    "Plugins extend Tácito: they send tasks, write notes or show cards while you record. Nothing runs until you approve it."
                ))
            ForEach(messages, id: \.self) { message in NoticeBanner(text: message) { clear(message) } }
            Picker("", selection: $filter) {
                ForEach(PluginFilter.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 420)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(entries.filter(filter.keeps)) { entry in card(entry) }
                if filter == .all || filter == .custom { createCard }
            }
            ForEach(main.invalidPlugins, id: \.dir) { invalid in
                Text(
                    L10n.text(
                        "Invalid plugin %@: %@", URL(fileURLWithPath: invalid.dir).lastPathComponent, invalid.error)
                )
                .font(.text(12)).foregroundStyle(Color.pinkText).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { model.onCatalog() }
    }

    private var messages: [String] {
        [main.pluginsError, main.pluginsChangeError, model.catalogError].filter { !$0.isEmpty }
            + (main.pluginsSDK
                ? []
                : [
                    L10n.text(
                        "The MCP SDK is missing: run `uv sync --project pipeline` and point `python` at the environment's"
                    )
                ])
    }

    private func clear(_ message: String) {
        if main.pluginsChangeError == message { main.pluginsChangeError = "" }
        if model.catalogError == message { model.catalogError = "" }
    }

    private func card(_ entry: PluginEntry) -> some View {
        Button {
            model.opened = entry.name
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    PluginTile(display: entry.display)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(entry.display.name).font(.text(14, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                            PluginBadge(bundled: entry.display.bundled)
                        }
                        Text(entry.display.summary).font(.text(12.5)).foregroundStyle(Color.secondary).lineLimit(2)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    PluginStatusText(entry: entry)
                    Spacer()
                    if entry.installed == nil {
                        PillButton(
                            title: L10n.text("Install"), symbol: "arrow.down", filled: true,
                            busy: model.busyPlugins.contains(entry.name)
                        ) { model.onInstall(entry.name) }
                    }
                }
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var createCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "hammer").font(.system(size: 16)).foregroundStyle(Color.secondary)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(
                            Color.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                Text(L10n.text("Make your own")).font(.text(14, .medium)).foregroundStyle(Color.ink)
            }
            Text(
                L10n.text(
                    "A folder with a plugin.json in ~/.config/tacito/plugins: an MCP server or a command, and the events it listens to."
                )
            )
            .font(.text(12.5)).foregroundStyle(Color.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                PillButton(title: L10n.text("Open the folder"), symbol: "folder") {
                    model.onShowFolder(NSString(string: "~/.config/tacito/plugins").expandingTildeInPath)
                }
                PillButton(title: L10n.text("Guide"), symbol: "book") {
                    if let url = URL(string: "https://github.com/davidandreuroqueta/tacito/blob/main/docs/plugins.md") {
                        model.onOpenURL(url)
                    }
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.6)))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
                Color.hairline, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }
}
