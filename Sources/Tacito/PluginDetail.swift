import SwiftUI
import TacitoCore

enum PluginWords {
    static func scope(_ scope: String) -> (symbol: String, text: String) {
        switch scope {
        case "meeting.meta": return ("info.circle", L10n.text("Title, date and participants of the meeting"))
        case "summary": return ("text.alignleft", L10n.text("The meeting summary"))
        case "tasks": return ("checklist", L10n.text("The tasks of the meeting"))
        case "notes": return ("square.and.pencil", L10n.text("Your notes"))
        case "transcript": return ("text.quote", L10n.text("The full transcript"))
        case "segments": return ("waveform", L10n.text("What is being said, while you record"))
        default: return ("questionmark.circle", scope)
        }
    }

    static func event(_ event: String) -> (symbol: String, text: String) {
        switch event {
        case "meeting.processed": return ("checkmark.seal", L10n.text("When a meeting has been processed"))
        case "task.send": return ("paperplane", L10n.text("When you send tasks from the Overview tab"))
        case "live.segments": return ("dot.radiowaves.left.and.right", L10n.text("Every few seconds while you record"))
        case "brief.daily": return ("sunrise", L10n.text("With the daily brief"))
        default: return ("bolt", event)
        }
    }
}

struct PluginDetail: View {
    @ObservedObject var main: MainModel
    @ObservedObject var model: SettingsModel
    let name: String

    var body: some View {
        let entries = PluginEntry.merge(installed: main.plugins, catalog: model.catalog)
        VStack(alignment: .leading, spacing: 22) {
            Button {
                model.opened = nil
            } label: {
                Label(SettingsPage.plugins.title, systemImage: "chevron.left").font(.text(13)).foregroundStyle(
                    Color.secondary)
            }
            .buttonStyle(.plain)
            if let entry = entries.first(where: { $0.name == name }) {
                header(entry)
                if let plugin = entry.installed, main.reviewing == plugin.name {
                    PluginApproval(model: main, plugin: plugin)
                }
                if let plugin = entry.installed, let error = plugin.lastError {
                    NoticeBanner(text: L10n.text("Last error (%@): %@", error.event, error.error)) {}
                }
                about(entry)
                if let plugin = entry.installed, !plugin.userConfig.isEmpty {
                    SettingsGroup(title: L10n.text("Configuration")) {
                        ForEach(plugin.userConfig, id: \.key) { field in
                            PluginConfigRow(model: main, plugin: plugin.name, field: field)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                        }
                    }
                }
                if let readme = PluginCatalog.readmeBody(entry.display.readme) {
                    SettingsGroup(title: L10n.text("How it works")) {
                        MarkdownLines(markdown: readme, size: 13)
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func header(_ entry: PluginEntry) -> some View {
        HStack(alignment: .top, spacing: 16) {
            PluginTile(display: entry.display, size: 64)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(entry.display.name).font(.system(size: 22, weight: .medium)).foregroundStyle(Color.ink)
                    PluginBadge(bundled: entry.display.bundled)
                }
                Text(
                    [entry.version.isEmpty ? nil : "v\(entry.version)", entry.display.author, entry.display.category]
                        .compactMap { $0 }.joined(separator: " · ")
                )
                .font(.text(12.5)).foregroundStyle(Color.secondary)
                PluginStatusText(entry: entry)
                actions(entry).padding(.top, 4)
            }
            Spacer()
        }
    }

    @ViewBuilder private func actions(_ entry: PluginEntry) -> some View {
        let busy = model.busyPlugins.contains(entry.name)
        HStack(spacing: 8) {
            if let plugin = entry.installed {
                switch plugin.status {
                case .enabled:
                    PillButton(title: L10n.text("Turn off"), symbol: "pause") { main.disablePlugin(plugin.name) }
                case .disabled, .needsApproval:
                    PillButton(title: L10n.text("Review and turn on"), symbol: "checkmark.shield", filled: true) {
                        main.reviewing = plugin.name
                    }
                }
                if entry.display.bundled {
                    PillButton(title: L10n.text("Uninstall"), symbol: "trash", busy: busy) {
                        main.reviewing = nil
                        model.onUninstall(entry.name)
                    }
                } else if let dir = entry.display.dir {
                    PillButton(title: L10n.text("Show in Finder"), symbol: "folder") { model.onShowFolder(dir) }
                }
            } else {
                PillButton(title: L10n.text("Install"), symbol: "arrow.down", filled: true, busy: busy) {
                    model.onInstall(entry.name)
                }
            }
            if let homepage = entry.display.homepage, let url = URL(string: homepage) {
                PillButton(title: L10n.text("Website"), symbol: "safari") { model.onOpenURL(url) }
            }
        }
    }

    private func about(_ entry: PluginEntry) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if !entry.description.isEmpty {
                Text(entry.description).font(.text(14)).foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !entry.scopes.isEmpty {
                SettingsGroup(
                    title: L10n.text("What it can see"),
                    footer: L10n.text("A plugin runs as your user, without a sandbox. Install only what you trust.")
                ) {
                    ForEach(Array(entry.scopes.enumerated()), id: \.element) { index, scope in
                        line(PluginWords.scope(scope), last: index == entry.scopes.count - 1)
                    }
                }
            }
            if !entry.events.isEmpty {
                SettingsGroup(title: L10n.text("When it acts")) {
                    ForEach(Array(entry.events.enumerated()), id: \.element) { index, event in
                        line(PluginWords.event(event), last: index == entry.events.count - 1)
                    }
                }
            }
        }
    }

    private func line(_ item: (symbol: String, text: String), last: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: item.symbol).font(.system(size: 13)).foregroundStyle(Color.secondary).frame(width: 20)
                Text(item.text).font(.text(13.5)).foregroundStyle(Color.ink)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            if !last { Rectangle().fill(Color.hairline).frame(height: 1).padding(.leading, 44) }
        }
    }
}
