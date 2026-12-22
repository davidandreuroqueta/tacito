import Foundation

public enum PluginStatus: String, Sendable {
    case disabled, enabled
    case needsApproval = "needs_approval"
}

public struct PluginServer: Decodable, Equatable, Sendable {
    public var name: String
    public var kind: String
    public var command: String?
    public var url: String?
    public var env: [String]?
    public var headers: [String]?
}

public struct PluginHook: Decodable, Equatable, Sendable {
    public var event: String
    public var index: Int
    public var kind: String
    public var label: String?
    public var server: String?
    public var tool: String?
    public var input: String?
    public var match: String?
    public var command: String?
    public var env: [String]?
}

public struct PluginConfigField: Decodable, Equatable, Sendable {
    public var key: String
    public var type: String
    public var title: String
    public var description: String
    public var sensitive: Bool
    public var required: Bool
    public var set: Bool
    public var value: String?

    enum CodingKeys: String, CodingKey { case key, type, title, description, sensitive, required, set, value }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? "string"
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? key
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        sensitive = try container.decodeIfPresent(Bool.self, forKey: .sensitive) ?? false
        required = try container.decodeIfPresent(Bool.self, forKey: .required) ?? false
        set = try container.decodeIfPresent(Bool.self, forKey: .set) ?? false
        if let text = try? container.decode(String.self, forKey: .value) {
            value = text
        } else if let flag = try? container.decode(Bool.self, forKey: .value) {
            value = flag ? "true" : "false"
        } else if let integer = try? container.decode(Int.self, forKey: .value) {
            value = String(integer)
        } else if let number = try? container.decode(Double.self, forKey: .value) {
            value = String(number)
        } else {
            value = nil
        }
    }
}

struct Lenient<T: Decodable>: Decodable {
    var value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

public struct PluginLastError: Decodable, Equatable, Sendable {
    public var event: String
    public var error: String
    public var at: String
}

public struct InvalidPlugin: Decodable, Equatable, Sendable {
    public var dir: String
    public var error: String
}

public struct PluginInfo: Decodable, Identifiable, Equatable, Sendable {
    public var name: String
    public var version: String
    public var description: String
    public var status: PluginStatus
    public var hash: String
    public var scopes: [String]
    public var servers: [PluginServer]
    public var hooks: [PluginHook]
    public var userConfig: [PluginConfigField]
    public var lastError: PluginLastError?
    public var display: PluginDisplay

    public var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, version, description, status, hash, scopes, servers, hooks
        case userConfig = "user_config"
        case lastError = "last_error"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        version = try container.decodeIfPresent(String.self, forKey: .version) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        status =
            (try? container.decode(String.self, forKey: .status)).flatMap(PluginStatus.init(rawValue:)) ?? .disabled
        hash = try container.decodeIfPresent(String.self, forKey: .hash) ?? ""
        scopes = try container.decodeIfPresent([String].self, forKey: .scopes) ?? []
        servers = try container.decodeIfPresent([PluginServer].self, forKey: .servers) ?? []
        hooks = try container.decodeIfPresent([PluginHook].self, forKey: .hooks) ?? []
        userConfig = try container.decodeIfPresent([PluginConfigField].self, forKey: .userConfig) ?? []
        lastError = try container.decodeIfPresent(PluginLastError.self, forKey: .lastError)
        display = PluginDisplay.read(decoder, name: name, description: description, bundled: nil)
    }
}

public struct PluginsResponse: Decodable, Equatable, Sendable {
    public var plugins: [PluginInfo]
    public var invalid: [InvalidPlugin]
    public var sdk: Bool

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        plugins = (try container.decodeIfPresent([Lenient<PluginInfo>].self, forKey: .plugins) ?? []).compactMap(
            \.value)
        invalid = (try container.decodeIfPresent([Lenient<InvalidPlugin>].self, forKey: .invalid) ?? []).compactMap(
            \.value)
        sdk = try container.decodeIfPresent(Bool.self, forKey: .sdk) ?? false
    }

    enum CodingKeys: String, CodingKey { case plugins, invalid, sdk }
}
