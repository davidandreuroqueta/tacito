import Foundation

public struct PluginEntry: Identifiable, Equatable, Sendable {
    public var name: String
    public var display: PluginDisplay
    public var version: String
    public var description: String
    public var scopes: [String]
    public var events: [String]
    public var installed: PluginInfo?
    public var available: Bool
    public var id: String { name }

    public static func merge(installed: [PluginInfo], catalog: [CatalogPlugin]) -> [PluginEntry] {
        var entries = installed.map { plugin in
            let bundled = catalog.first { $0.name == plugin.name }
            var display = plugin.display
            if let bundled {
                display.bundled = true
                if display.name == plugin.name { display.name = bundled.display.name }
                if display.summary == plugin.description { display.summary = bundled.display.summary }
                if display.category == nil { display.category = bundled.display.category }
                if display.author == nil { display.author = bundled.display.author }
                if display.readme == nil { display.readme = bundled.display.readme }
                if display.symbol == nil && display.icon == nil {
                    display.symbol = bundled.display.symbol
                    display.tint = bundled.display.tint
                }
            }
            return PluginEntry(
                name: plugin.name, display: display, version: plugin.version, description: plugin.description,
                scopes: plugin.scopes,
                events: plugin.hooks.map(\.event).reduce(into: []) { if !$0.contains($1) { $0.append($1) } },
                installed: plugin, available: bundled != nil)
        }
        for item in catalog where !entries.contains(where: { $0.name == item.name }) {
            entries.append(
                PluginEntry(
                    name: item.name, display: item.display, version: item.version, description: item.description,
                    scopes: item.scopes, events: item.events, installed: nil, available: true))
        }
        return entries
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
