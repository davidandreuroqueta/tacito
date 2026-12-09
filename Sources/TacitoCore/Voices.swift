import Foundation

public struct Voice: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let track: String
    public var name: String?
    public var source: String?
    public var similarity: Double?
    public let seconds: Double
    public let sample: [Double]

    public init(
        id: String, track: String, name: String? = nil, source: String? = nil, similarity: Double? = nil,
        seconds: Double, sample: [Double]
    ) {
        self.id = id
        self.track = track
        self.name = name
        self.source = source
        self.similarity = similarity
        self.seconds = seconds
        self.sample = sample
    }
}

public struct VoicesFile: Codable, Equatable {
    public var invitees: [String]?
    public var voices: [Voice]
}

public enum Voices {
    public static let fileName = MeetingFiles.voices

    public static func read(_ data: Data) -> VoicesFile? {
        try? JSONDecoder().decode(VoicesFile.self, from: LegacyKeys.upgrade(.voices, data))
    }

    public static func audio(track: String, files: [String]) -> String? {
        let available = Set(files)
        return MeetingFiles.audioCandidates(track: track).first { available.contains($0) }
    }

    public static func segment(_ voice: Voice) -> (start: Double, end: Double) {
        let start = max(0, voice.sample.first ?? 0)
        let end = voice.sample.count > 1 ? voice.sample[1] : start + 5
        return (start, min(start + 8, max(end, start + 2)))
    }

    public static func changes(_ voices: [Voice], typed: [String: String]) -> [String: String] {
        var changes: [String: String] = [:]
        for voice in voices {
            let typedName = (typed[voice.id] ?? voice.name ?? "").split(whereSeparator: \.isWhitespace).joined(
                separator: " ")
            let current = voice.name ?? ""
            if typedName != current || (!typedName.isEmpty && voice.source != "manual") {
                changes[voice.id] = typedName
            }
        }
        return changes
    }

    public static func typedNames(_ voices: [Voice]) -> [String: String] {
        Dictionary(voices.map { ($0.id, $0.name ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    public static func namingOutcome(_ output: String, code: Int32) -> Result<Void, CommandFailure> {
        let last = output.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        guard let answer = (try? JSONSerialization.jsonObject(with: Data(last.utf8))) as? [String: Any] else {
            return .failure(CommandFailure(L10n.phrase("the pipeline did not answer")))
        }
        guard answer["state"] as? String == "error" else { return .success(()) }
        return .failure(
            (answer["error"] as? String).map(CommandFailure.init)
                ?? CommandFailure(L10n.phrase("the pipeline did not say why")))
    }

    public static func unnamedCount(_ voices: [Voice]) -> Int { voices.filter { ($0.name ?? "").isEmpty }.count }

    public static func sourceLabel(_ voice: Voice) -> String {
        guard let name = voice.name, !name.isEmpty else { return L10n.text("No name") }
        switch voice.source {
        case "known":
            return voice.similarity.map { L10n.text("Recognized (%lld %%)", Int(($0 * 100).rounded())) }
                ?? L10n.text("Recognized")
        case "calendar": return L10n.text("From the calendar")
        default: return L10n.text("Set by you")
        }
    }

    public static func duration(_ seconds: Double) -> String {
        let totalSeconds = Int(seconds.rounded())
        return totalSeconds >= 60
            ? L10n.text("%lld min %lld s", totalSeconds / 60, totalSeconds % 60) : L10n.text("%lld s", totalSeconds)
    }
}
