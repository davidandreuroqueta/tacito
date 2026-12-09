import Foundation

public struct MeetingApp: Codable, Equatable, Sendable {
    public var name: String
    public var bundles: [String]
    public var browser: Bool

    public init(name: String, bundles: [String], browser: Bool = false) {
        self.name = name
        self.bundles = bundles
        self.browser = browser
    }

    public func contains(bundle: String) -> Bool {
        let lowered = bundle.lowercased()
        return bundles.contains { lowered.hasPrefix($0.lowercased()) }
    }
}

public struct LiveConfig: Codable, Equatable, Sendable {
    public var backgroundTranscription: Bool

    public static let `default` = LiveConfig(backgroundTranscription: true)

    public init(backgroundTranscription: Bool) { self.backgroundTranscription = backgroundTranscription }

    enum CodingKeys: String, CodingKey { case backgroundTranscription = "background_transcription" }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        backgroundTranscription =
            try container.decodeIfPresent(Bool.self, forKey: .backgroundTranscription)
            ?? LiveConfig.default.backgroundTranscription
    }
}

public enum PromptMode: String, Codable, CaseIterable, Sendable {
    case auto, panel, notification, both
}

public enum SystemAudioScope: String, Codable, CaseIterable, Sendable {
    case app, global
}

protocol LenientValue: RawRepresentable, CaseIterable where RawValue == String {}

extension LenientValue {
    init?(lenient text: String) {
        let wanted = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard let match = Self.allCases.first(where: { $0.rawValue == wanted }) else { return nil }
        self = match
    }
}

extension PromptMode: LenientValue {}
extension SystemAudioScope: LenientValue {}
