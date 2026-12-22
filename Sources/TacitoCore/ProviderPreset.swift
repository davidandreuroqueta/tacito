import Foundation

public struct ProviderPreset: Equatable, Sendable, Identifiable {
    public enum Place: Equatable, Sendable { case subscription, cloud, local }
    public var id: String
    public var provider: String
    public var baseURL: String?
    public var place: Place
    public var needsKey: Bool
    public var model: String?

    public static let all: [ProviderPreset] = [
        ProviderPreset(
            id: "claude-code", provider: "claude-code", baseURL: nil, place: .subscription, needsKey: false,
            model: nil),
        ProviderPreset(
            id: "anthropic", provider: "anthropic", baseURL: "https://api.anthropic.com", place: .cloud, needsKey: true,
            model: nil),
        ProviderPreset(
            id: "openai", provider: "openai-compatible", baseURL: "https://api.openai.com/v1", place: .cloud,
            needsKey: true, model: nil),
        ProviderPreset(
            id: "openrouter", provider: "openai-compatible", baseURL: "https://openrouter.ai/api/v1", place: .cloud,
            needsKey: true, model: nil),
        ProviderPreset(
            id: "ollama", provider: "openai-compatible", baseURL: "http://localhost:11434/v1", place: .local,
            needsKey: false, model: nil),
        ProviderPreset(
            id: "lmstudio", provider: "openai-compatible", baseURL: "http://localhost:1234/v1", place: .local,
            needsKey: false, model: nil),
        ProviderPreset(
            id: "custom", provider: "openai-compatible", baseURL: nil, place: .cloud, needsKey: false, model: nil),
    ]

    public static func current(_ llm: LLMSettings) -> ProviderPreset {
        switch llm.provider {
        case "claude-code": return all[0]
        case "anthropic": return all[1]
        default:
            let base = llm.openaiCompatible.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return all.first { $0.provider == "openai-compatible" && $0.baseURL.map { $0 == base } == true }
                ?? all[all.count - 1]
        }
    }
}

extension LLMSettings {
    public var needsModel: Bool { effectiveModel("summary") == nil }
}

extension ModelList {
    public func firstModel(for llm: LLMSettings) -> String? {
        guard llm.needsModel, ProviderPreset.current(llm).place == .local else { return nil }
        return suggested
    }
}

public enum SettingsCommand {
    public static let roles = ["summary", "after", "email", "live", "brief"]
    public static let get = ["settings", "get"]
    public static let test = ["settings", "test-llm"]

    public static func set(_ key: String, json value: Any?) -> [String]? {
        let wrapped: Any = value ?? NSNull()
        guard let data = try? JSONSerialization.data(withJSONObject: [wrapped], options: [.fragmentsAllowed]),
            let array = String(data: data, encoding: .utf8)
        else { return nil }
        return ["settings", "set", key, String(array.dropFirst().dropLast())]
    }

    public static func secret(_ provider: String, unset: Bool) -> [String] {
        ["settings", "secret", provider] + (unset ? ["--unset"] : [])
    }

    public static func models(provider: String, baseURL: String?) -> [String] {
        ["models", "--provider", provider] + (baseURL.map { ["--base-url", $0] } ?? [])
    }

    public static func models(for llm: LLMSettings) -> [String] {
        models(
            provider: llm.provider,
            baseURL: llm.provider == "openai-compatible" ? llm.openaiCompatible.baseURL : nil)
    }

    public static func usage(days: Int) -> [String] { ["usage", "--days", String(days)] }
}
