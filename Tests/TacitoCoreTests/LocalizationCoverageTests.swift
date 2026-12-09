import XCTest

final class LocalizationCoverageTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    private static let sources = root.appendingPathComponent("Sources")
    private static let resources = sources.appendingPathComponent("TacitoCore/Resources")
    private static let brands = [
        "Tácito", "Tacito", "Teams", "Linear", "Pipeline", "Outlook", "Finder", "MCP", "HEVC",
    ]

    private static func swiftFiles(under dir: URL) -> [URL] {
        let walker = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)
        return (walker?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
    }

    private static func withoutInterpolations(_ literal: String) -> String {
        var out = ""
        var depth = 0
        var chars = Array(literal)[...]
        while let character = chars.popFirst() {
            if depth > 0 {
                if character == "(" { depth += 1 } else if character == ")" { depth -= 1 }
            } else if character == "\\", chars.first == "(" {
                chars.removeFirst()
                depth = 1
            } else {
                out.append(character)
            }
        }
        return out
    }

    private static func unescape(_ literal: String) -> String {
        var out = ""
        var iterator = literal.makeIterator()
        while let character = iterator.next() {
            guard character == "\\", let escaped = iterator.next() else {
                out.append(character)
                continue
            }
            switch escaped {
            case "n": out.append("\n")
            case "t": out.append("\t")
            case "u":
                _ = iterator.next()
                var hex = ""
                while let digit = iterator.next(), digit != "}" { hex.append(digit) }
                if let codePoint = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(codePoint) {
                    out.unicodeScalars.append(scalar)
                }
            default: out.append(escaped)
            }
        }
        return out
    }

    private static func usedKeys(_ function: String) throws -> Set<String> {
        let pattern = try NSRegularExpression(
            pattern: ##"L10n\."## + function + ##"\(\s*(?:#"(.*?)"#|"((?:\\.|[^"\\])*)")"##)
        var keys = Set<String>()
        for file in swiftFiles(under: sources) {
            let text = try String(contentsOf: file, encoding: .utf8)
            let whole = NSRange(text.startIndex..., in: text)
            for match in pattern.matches(in: text, range: whole) {
                if let raw = Range(match.range(at: 1), in: text) {
                    keys.insert(String(text[raw]))
                } else if let normal = Range(match.range(at: 2), in: text) {
                    keys.insert(unescape(String(text[normal])))
                }
            }
        }
        return keys
    }

    private static func catalog(_ name: String) throws -> (all: Set<String>, translated: Set<String>) {
        let data = try Data(contentsOf: resources.appendingPathComponent(name))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(json["strings"] as? [String: [String: Any]])
        var translated = Set<String>()
        for (key, entry) in strings {
            let spanish = (entry["localizations"] as? [String: Any])?["es"] as? [String: Any]
            let unit = (spanish?["stringUnit"] as? [String: Any])?["value"] as? String
            if unit != nil || spanish?["variations"] != nil { translated.insert(key) }
        }
        return (Set(strings.keys), translated)
    }

    func testEveryKeyUsedInCodeHasASpanishTranslation() throws {
        let text = try Self.catalog("Localizable.xcstrings")
        let fixtures = try Self.catalog("Fixtures.xcstrings")
        XCTAssertEqual(try Self.usedKeys("text").union(Self.usedKeys("phrase")).subtracting(text.translated), [])
        XCTAssertEqual(try Self.usedKeys("fixture").subtracting(fixtures.translated), [])
    }

    func testCatalogHasNoUnusedKeys() throws {
        XCTAssertEqual(
            try Self.catalog("Localizable.xcstrings").all.subtracting(
                try Self.usedKeys("text").union(Self.usedKeys("phrase"))),
            [])
        XCTAssertEqual(try Self.catalog("Fixtures.xcstrings").all.subtracting(try Self.usedKeys("fixture")), [])
    }

    func testNoUserFacingLiteralBypassesL10n() throws {
        let patterns = [
            #"\b(?:Text|Button|Toggle|Section|Label|TextField|SecureField|Picker)\(\s*"((?:\\.|[^"\\])*)""#,
            #"\.(?:help|accessibilityLabel|accessibilityValue|navigationTitle)\(\s*"((?:\\.|[^"\\])*)""#,
            #"\b(?:title|text|help|placeholder|purpose|note|meta):\s*"((?:\\.|[^"\\])*)""#,
            #"NSMenuItem\(title:\s*"((?:\\.|[^"\\])*)""#,
            #"\b(?:messageText|informativeText|title|stringValue|placeholderString)\s*=\s*"((?:\\.|[^"\\])*)""#,
        ].map { try! NSRegularExpression(pattern: $0) }
        var offending: [String] = []
        for file in Self.swiftFiles(under: Self.sources.appendingPathComponent("Tacito")) {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (number, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                for pattern in patterns {
                    for match in pattern.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                        guard let range = Range(match.range(at: 1), in: line) else { continue }
                        var literal = Self.withoutInterpolations(String(line[range]))
                        for brand in Self.brands { literal = literal.replacingOccurrences(of: brand, with: "") }
                        if literal.contains(where: \.isLetter) {
                            offending.append(
                                "\(file.lastPathComponent):\(number + 1): \(line.trimmingCharacters(in: .whitespaces))")
                        }
                    }
                }
            }
        }
        XCTAssertEqual(offending, [])
    }
}
