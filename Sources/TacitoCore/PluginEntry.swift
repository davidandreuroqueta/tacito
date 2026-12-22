import Foundation

public struct PluginEntry: Identifiable, Equatable, Sendable {
    public var name: String
    public var display: PluginDisplay
    public var version: String
    public var description: String
    public var scopes: [String]
    public var events: [String]
    public var installed: PluginInfo?
    public var id: String { name }

    public static func merge(installed: [PluginInfo], catalog: [CatalogPlugin]) -> [PluginEntry] {
        var entries = installed.map { plugin in
            PluginEntry(
                name: plugin.name, display: plugin.display, version: plugin.version, description: plugin.description,
                scopes: plugin.scopes,
                events: plugin.hooks.map(\.event).reduce(into: []) { if !$0.contains($1) { $0.append($1) } },
                installed: plugin)
        }
        for item in catalog where !entries.contains(where: { $0.name == item.name }) {
            entries.append(
                PluginEntry(
                    name: item.name, display: item.display, version: item.version, description: item.description,
                    scopes: item.scopes, events: item.events, installed: nil))
        }
        return entries
    }
}

extension PluginEntry {
    public static func uninstallWarning(modified: Bool) -> String {
        modified
            ? L10n.text("This deletes its folder, with everything you changed in it, and the keys you saved for it.")
            : L10n.text("This deletes its folder and the keys you saved for it.")
    }
}

public enum UsageFormat {
    public static func tokens(_ count: Int) -> String {
        count >= 1_000_000
            ? String(format: "%.1fM", Double(count) / 1_000_000)
            : (count >= 1000 ? String(format: "%.1fk", Double(count) / 1000) : String(count))
    }

    public static func dollars(_ value: Double) -> String { String(format: "$%.2f", value) }
}
