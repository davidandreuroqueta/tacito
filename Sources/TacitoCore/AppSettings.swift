import Foundation

public struct ProviderEndpoint: Decodable, Equatable, Sendable {
    public var baseURL: String
    public var keySet: Bool
    public var keyRequired: Bool

    enum CodingKeys: String, CodingKey {
        case baseURL = "base_url"
        case keySet = "key_set"
        case keyRequired = "key_required"
    }

    public init(baseURL: String, keySet: Bool, keyRequired: Bool = true) {
        self.baseURL = baseURL
        self.keySet = keySet
        self.keyRequired = keyRequired
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        baseURL = (try? container.decodeIfPresent(String.self, forKey: .baseURL)) ?? ""
        keySet = (try? container.decodeIfPresent(Bool.self, forKey: .keySet)) ?? false
        keyRequired = (try? container.decodeIfPresent(Bool.self, forKey: .keyRequired)) ?? true
    }
}

public struct ClaudeCodeStatus: Decodable, Equatable, Sendable {
    public var found: Bool
    public var path: String?

    public init(found: Bool, path: String?) {
        self.found = found
        self.path = path
    }
}

public struct LLMSettings: Decodable, Equatable, Sendable {
    public var provider: String
    public var models: [String: String?]
    public var effective: [String: String?]
    public var anthropic: ProviderEndpoint
    public var openaiCompatible: ProviderEndpoint
    public var claudeCode: ClaudeCodeStatus

    enum CodingKeys: String, CodingKey {
        case provider, models, effective, anthropic
        case openaiCompatible = "openai_compatible"
        case claudeCode = "claude_code"
    }

    public init(
        provider: String, models: [String: String?], effective: [String: String?], anthropic: ProviderEndpoint,
        openaiCompatible: ProviderEndpoint, claudeCode: ClaudeCodeStatus
    ) {
        self.provider = provider
        self.models = models
        self.effective = effective
        self.anthropic = anthropic
        self.openaiCompatible = openaiCompatible
        self.claudeCode = claudeCode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        provider = try container.decode(String.self, forKey: .provider)
        models = (try? container.decodeIfPresent([String: String?].self, forKey: .models)) ?? [:]
        effective = (try? container.decodeIfPresent([String: String?].self, forKey: .effective)) ?? [:]
        anthropic =
            (try? container.decodeIfPresent(ProviderEndpoint.self, forKey: .anthropic))
            ?? ProviderEndpoint(baseURL: "", keySet: false)
        openaiCompatible =
            (try? container.decodeIfPresent(ProviderEndpoint.self, forKey: .openaiCompatible))
            ?? ProviderEndpoint(baseURL: "", keySet: false, keyRequired: false)
        claudeCode =
            (try? container.decodeIfPresent(ClaudeCodeStatus.self, forKey: .claudeCode))
            ?? ClaudeCodeStatus(found: false, path: nil)
    }

    public func model(_ role: String) -> String? { models[role] ?? nil }
    public func effectiveModel(_ role: String) -> String? { effective[role] ?? nil }
}

public struct AppSettings: Decodable, Equatable, Sendable {
    public var me: String
    public var language: String
    public var engine: String
    public var engines: [String]
    public var voicesEnabled: Bool
    public var summaryEnabled: Bool
    public var summaryStructured: Bool
    public var emailStyle: String?
    public var myEmail: String?
    public var llm: LLMSettings

    enum CodingKeys: String, CodingKey {
        case me, language, engine, engines, llm
        case voicesEnabled = "voices_enabled"
        case summaryEnabled = "summary_enabled"
        case summaryStructured = "summary_structured"
        case emailStyle = "email_style"
        case myEmail = "my_email"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        me = (try? container.decodeIfPresent(String.self, forKey: .me)) ?? ""
        language = (try? container.decodeIfPresent(String.self, forKey: .language)) ?? "en"
        engine = (try? container.decodeIfPresent(String.self, forKey: .engine)) ?? ""
        engines = (try? container.decodeIfPresent([String].self, forKey: .engines)) ?? []
        voicesEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .voicesEnabled)) ?? true
        summaryEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .summaryEnabled)) ?? true
        summaryStructured = (try? container.decodeIfPresent(Bool.self, forKey: .summaryStructured)) ?? true
        emailStyle = (try? container.decodeIfPresent(String.self, forKey: .emailStyle)) ?? nil
        myEmail = (try? container.decodeIfPresent(String.self, forKey: .myEmail)) ?? nil
        llm = try container.decode(LLMSettings.self, forKey: .llm)
    }
}

public struct SettingsResponse: Decodable, Equatable, Sendable {
    public var settings: AppSettings
}

public struct LLMTest: Decodable, Equatable, Sendable {
    public var working: Bool
    public var detail: String
    public var seconds: Double

    public init(working: Bool, detail: String, seconds: Double) {
        self.working = working
        self.detail = detail
        self.seconds = seconds
    }
}

public struct ModelList: Decodable, Equatable, Sendable {
    public var provider: String
    public var models: [String]
    public var suggested: String?
    public var error: String?

    public init(provider: String, models: [String], suggested: String?, error: String?) {
        self.provider = provider
        self.models = models
        self.suggested = suggested
        self.error = error
    }
}
