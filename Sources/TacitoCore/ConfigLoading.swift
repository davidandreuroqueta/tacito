import Foundation

public enum ConfigProblem: Equatable, Sendable {
    case unreadable(path: String)
    case invalidJSON(path: String)
    case invalidValues(path: String, keys: [String])

    public var message: String { phrase.text }

    public var english: String { phrase.english }

    private var phrase: Phrase {
        switch self {
        case .unreadable(let path):
            return L10n.phrase("I cannot read %@; using the last valid settings", path)
        case .invalidJSON(let path):
            return L10n.phrase("%@ is not valid JSON; using the last valid settings", path)
        case .invalidValues(let path, let keys):
            return L10n.phrase(
                "%@ has invalid values (%@); those keep their last valid value", path,
                keys.joined(separator: ", "))
        }
    }
}

public struct ConfigReading: Equatable, Sendable {
    public var config: Config
    public var problem: ConfigProblem?

    public init(config: Config, problem: ConfigProblem? = nil) {
        self.config = config
        self.problem = problem
    }
}

extension Config {
    public static func read(_ data: Data, legacy: Bool = false, fallback: Config = .default) -> ConfigReading? {
        let parsed = (try? JSONSerialization.jsonObject(with: data)).map { LegacyKeys.upgrade(.config, object: $0) }
        guard var object = parsed as? [String: Any] else { return nil }
        if legacy { object.merge(LegacyConfig.defaults) { own, _ in own } }
        guard let upgraded = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        let context = ConfigDecodingContext(fallback: fallback)
        let decoder = JSONDecoder()
        decoder.userInfo[ConfigDecodingContext.userInfoKey] = context
        guard let config = try? decoder.decode(Config.self, from: upgraded) else { return nil }
        guard !context.invalidKeys.isEmpty else { return ConfigReading(config: config) }
        return ConfigReading(config: config, problem: .invalidValues(path: "", keys: context.invalidKeys))
    }

    public static func load(
        path: String = Config.path, legacyPath: String = Config.legacyPath, fallback: Config = .default
    ) -> ConfigReading {
        let files = FileManager.default
        if files.fileExists(atPath: path) { return load(file: path, legacy: false, fallback: fallback) }
        guard files.fileExists(atPath: legacyPath) else { return ConfigReading(config: .default) }
        var reading = load(file: legacyPath, legacy: true, fallback: fallback)
        switch reading.problem {
        case .unreadable?, .invalidJSON?:
            reading.config = read(Data("{}".utf8), legacy: true, fallback: fallback)?.config ?? fallback
        case .invalidValues?, nil: break
        }
        return reading
    }

    private static func load(file: String, legacy: Bool, fallback: Config) -> ConfigReading {
        guard let data = FileManager.default.contents(atPath: file) else {
            return ConfigReading(config: fallback, problem: .unreadable(path: file))
        }
        guard let reading = read(data, legacy: legacy, fallback: fallback) else {
            return ConfigReading(config: fallback, problem: .invalidJSON(path: file))
        }
        guard case .invalidValues(_, let keys) = reading.problem else { return reading }
        return ConfigReading(config: reading.config, problem: .invalidValues(path: file, keys: keys))
    }
}
