import Foundation

public enum L10n {
    nonisolated(unsafe) public static var language: String?

    public static var code: String {
        if let language { return language }
        let available = Array(Set(Bundle.module.localizations.filter { $0 != "Base" } + ["en"])).sorted()
        return Bundle.preferredLocalizations(from: available, forPreferences: Locale.preferredLanguages).first ?? "en"
    }

    public static func text(_ key: String, _ args: CVarArg...) -> String {
        format(lookup(key, table: "Localizable"), args)
    }

    public static func phrase(_ key: String, _ args: CVarArg...) -> Phrase {
        Phrase(
            text: format(lookup(key, table: "Localizable"), args),
            english: String(format: key, locale: Locale(identifier: "en_US_POSIX"), arguments: args.map(\.inEnglish)))
    }

    public static func fixture(_ key: String) -> String { lookup(key, table: "Fixtures") }

    private static func lookup(_ key: String, table: String) -> String {
        guard let path = Bundle.module.path(forResource: code, ofType: "lproj"), let chosen = Bundle(path: path) else {
            return key
        }
        return chosen.localizedString(forKey: key, value: key, table: table)
    }

    private static func format(_ format: String, _ args: [CVarArg]) -> String {
        guard !args.isEmpty || format.contains("%") else { return format }
        return String(
            format: format, locale: Locale(identifier: language ?? Locale.preferredLanguages.first ?? "en"),
            arguments: args)
    }
}
