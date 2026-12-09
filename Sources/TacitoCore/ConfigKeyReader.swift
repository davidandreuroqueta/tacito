import Foundation

final class ConfigDecodingContext: @unchecked Sendable {
    let fallback: Config
    private let lock = NSLock()
    private var rejected: [String] = []

    init(fallback: Config) { self.fallback = fallback }

    var invalidKeys: [String] { lock.withLock { rejected } }

    func reject(_ key: String) { lock.withLock { rejected.append(key) } }

    static let userInfoKey = CodingUserInfoKey(rawValue: "tacito.config.context")!
}

struct ConfigKeyReader {
    private let container: KeyedDecodingContainer<Config.CodingKeys>
    private let context: ConfigDecodingContext?

    init(_ container: KeyedDecodingContainer<Config.CodingKeys>, decoder: Decoder) {
        self.container = container
        context = decoder.userInfo[ConfigDecodingContext.userInfoKey] as? ConfigDecodingContext
    }

    var lastValid: Config { context?.fallback ?? .default }

    func value<T: Decodable>(_ key: Config.CodingKeys, _ field: KeyPath<Config, T>) -> T {
        switch Result(catching: { try container.decodeIfPresent(T.self, forKey: key) }) {
        case .success(let found?): return found
        case .success(nil): return Config.default[keyPath: field]
        case .failure: return rejected(key, field)
        }
    }

    func choice<T: LenientValue>(_ key: Config.CodingKeys, _ field: KeyPath<Config, T>) -> T {
        switch Result(catching: { try container.decodeIfPresent(String.self, forKey: key) }) {
        case .success(let text?): return T(lenient: text) ?? rejected(key, field)
        case .success(nil): return Config.default[keyPath: field]
        case .failure: return rejected(key, field)
        }
    }

    private func rejected<T>(_ key: Config.CodingKeys, _ field: KeyPath<Config, T>) -> T {
        context?.reject(key.stringValue)
        return lastValid[keyPath: field]
    }
}
