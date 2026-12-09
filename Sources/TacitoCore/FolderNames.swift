import Foundation

public enum FolderNames {
    public static func clean(_ title: String, maxLength: Int = 60) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>\n\r\t")
        var cleaned = title.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(
                of: "^((re|fw|rv|fwd|aw):\\s*)+", with: "", options: [.regularExpression, .caseInsensitive])
        cleaned = cleaned.components(separatedBy: forbidden).joined(separator: " ")
        let words = cleaned.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var slug = words.joined(separator: "-")
        while slug.contains("--") { slug = slug.replacingOccurrences(of: "--", with: "-") }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-.·"))
        if slug.count > maxLength {
            slug = String(slug.prefix(maxLength)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        }
        return slug.isEmpty ? "Meeting" : slug
    }

    public static func folder(date: Date, title: String, timeZone: TimeZone = .current) -> String {
        fixedFormat("yyyy-MM-dd_HHmm", timeZone: timeZone).string(from: date) + "_" + clean(title)
    }

    public static func day(_ date: Date, timeZone: TimeZone = .current) -> String {
        fixedFormat("yyyy-MM-dd", timeZone: timeZone).string(from: date)
    }

    public static func fixedFormat(_ format: String, timeZone: TimeZone = .current) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}
