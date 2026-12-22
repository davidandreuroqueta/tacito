import Foundation

public struct PluginDisplay: Equatable, Sendable {
    public var name: String
    public var summary: String
    public var category: String?
    public var author: String?
    public var homepage: String?
    public var icon: String?
    public var symbol: String?
    public var tint: String?
    public var readme: String?
    public var bundled: Bool
    public var modified: Bool
    public var dir: String?

    public init(
        name: String, summary: String, category: String? = nil, author: String? = nil, homepage: String? = nil,
        icon: String? = nil, symbol: String? = nil, tint: String? = nil, readme: String? = nil, bundled: Bool = false,
        modified: Bool = false, dir: String? = nil
    ) {
        self.name = name
        self.summary = summary
        self.category = category
        self.author = author
        self.homepage = homepage
        self.icon = icon
        self.symbol = symbol
        self.tint = tint
        self.readme = readme
        self.bundled = bundled
        self.modified = modified
        self.dir = dir
    }

    enum Keys: String, CodingKey {
        case displayName = "display_name"
        case summary, category, author, homepage, icon, symbol, tint, readme, source, modified, dir
    }

    static func read(_ decoder: Decoder, name: String, description: String, bundled: Bool?) -> PluginDisplay {
        let container = try? decoder.container(keyedBy: Keys.self)
        func text(_ key: Keys) -> String? {
            guard let value = (try? container?.decodeIfPresent(String.self, forKey: key)) ?? nil else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return PluginDisplay(
            name: text(.displayName) ?? name, summary: text(.summary) ?? description, category: text(.category),
            author: text(.author), homepage: text(.homepage), icon: text(.icon), symbol: text(.symbol),
            tint: text(.tint).flatMap { PluginDisplay.isTint($0) ? $0 : nil }, readme: text(.readme),
            bundled: bundled ?? (text(.source) == "bundled"),
            modified: ((try? container?.decodeIfPresent(Bool.self, forKey: .modified)) ?? nil) ?? false,
            dir: text(.dir))
    }

    public static func isTint(_ value: String) -> Bool {
        value.count == 7 && value.hasPrefix("#") && value.dropFirst().allSatisfy(\.isHexDigit)
    }

    public static func rgb(_ tint: String?) -> (red: Double, green: Double, blue: Double)? {
        guard let tint, isTint(tint), let value = UInt32(tint.dropFirst(), radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }
}

public struct CatalogPlugin: Decodable, Identifiable, Equatable, Sendable {
    public var name: String
    public var version: String
    public var description: String
    public var display: PluginDisplay
    public var scopes: [String]
    public var events: [String]
    public var installed: Bool
    public var id: String { name }

    enum CodingKeys: String, CodingKey { case name, version, description, scopes, events, installed }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        version = try container.decodeIfPresent(String.self, forKey: .version) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        scopes = (try? container.decodeIfPresent([String].self, forKey: .scopes)) ?? []
        events = (try? container.decodeIfPresent([String].self, forKey: .events)) ?? []
        installed = (try? container.decodeIfPresent(Bool.self, forKey: .installed)) ?? false
        display = PluginDisplay.read(decoder, name: name, description: description, bundled: true)
    }
}

public struct CatalogResponse: Decodable, Equatable, Sendable {
    public var dir: String
    public var plugins: [CatalogPlugin]

    enum CodingKeys: String, CodingKey { case dir, plugins }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dir = (try? container.decodeIfPresent(String.self, forKey: .dir)) ?? ""
        plugins = ((try? container.decodeIfPresent([Lenient<CatalogPlugin>].self, forKey: .plugins)) ?? [])
            .compactMap(\.value)
    }
}

public enum PluginCatalog {
    public static func arguments() -> [String] { ["plugins", "catalog", "--json"] }
    public static func install(_ name: String) -> [String] { ["plugins", "install", name] }
    public static func uninstall(_ name: String) -> [String] { ["plugins", "uninstall", name] }

    public static func readmeBody(_ readme: String?) -> String? {
        guard let readme else { return nil }
        var lines = readme.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if let first = lines.first, first.hasPrefix("# ") { lines.removeFirst() }
        var inFence = false
        var kept: [String] = []
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inFence.toggle()
                continue
            }
            kept.append(inFence ? "    " + line : line)
        }
        let body = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? nil : body
    }
}
