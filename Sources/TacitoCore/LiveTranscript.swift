import Foundation

public struct Segment: Codable, Hashable, Sendable {
    public var speaker: String
    public var start: Double
    public var end: Double
    public var text: String

    public init(speaker: String, start: Double, end: Double, text: String) {
        self.speaker = speaker
        self.start = start
        self.end = end
        self.text = text
    }

    public var isMe: Bool { speaker == "me" }

    public static func read(line: String) -> Segment? {
        try? JSONDecoder().decode(Segment.self, from: LegacyKeys.upgrade(.liveSegment, Data(line.utf8)))
    }
}

public struct SegmentsResponse: Decodable, Equatable, Sendable {
    public var since: Double
    public var coveredUntil: Double
    public var segments: [Segment]

    enum CodingKeys: String, CodingKey {
        case since
        case coveredUntil = "covered_until"
        case segments
    }

    public init(since: Double, coveredUntil: Double, segments: [Segment]) {
        self.since = since
        self.coveredUntil = coveredUntil
        self.segments = segments
    }
}

public enum SpeakerFilter: String, CaseIterable, Sendable {
    case all
    case me
    case others

    public var title: String {
        switch self {
        case .all: return L10n.text("All")
        case .me: return L10n.text("Me")
        case .others: return L10n.text("Others")
        }
    }

    public func admits(_ segment: Segment) -> Bool {
        switch self {
        case .all: return true
        case .me: return segment.isMe
        case .others: return !segment.isMe
        }
    }
}

public struct Match: Hashable, Sendable {
    public var segment: Int
    public var range: Range<String.Index>
}

public enum LiveTranscript {
    public static let maxSegments = 6000
    public static let panelFile = "live/panel.json"
    public static let cardsFile = "live/cards.json"
    public static let overlap: Double = 30
    public static let namingDuration: Double = 60

    public static func segmentsArguments(folder: String, since: Double) -> [String] {
        ["live", folder, "--segments", "--since", String(format: "%.1f", max(0, since))]
    }

    public static func nextSince(coveredUntil: Double) -> Double { max(0, coveredUntil - overlap) }

    public static func panelArguments(folder: String) -> [String] { ["live", folder, "--mode", "panel"] }

    public static func cardsArguments(folder: String) -> [String] { ["live", folder, "--cards"] }

    public static func merge(_ previous: [Segment], _ new: [Segment]) -> [Segment] {
        var seen = Set(previous.map { Key(speaker: $0.speaker, start: $0.start) })
        var all = previous
        for segment in new where seen.insert(Key(speaker: segment.speaker, start: segment.start)).inserted {
            all.append(segment)
        }
        all.sort { $0.start == $1.start ? $0.speaker < $1.speaker : $0.start < $1.start }
        return Array(all.suffix(maxSegments))
    }

    private struct Key: Hashable {
        let speaker: String
        let start: Double
    }

    public static func filter(_ segments: [Segment], speaker: SpeakerFilter) -> [Segment] {
        segments.filter(speaker.admits)
    }

    public static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        var found: [Range<String.Index>] = []
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
            let range = text.range(
                of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<text.endIndex)
        {
            found.append(range)
            searchStart = range.upperBound
        }
        return found
    }

    public static func matches(_ segments: [Segment], query: String) -> [Match] {
        segments.enumerated().flatMap { index, segment in
            ranges(of: query, in: segment.text).map { Match(segment: index, range: $0) }
        }
    }

    public static func count(active: Int, total: Int) -> String {
        total == 0 ? "0" : L10n.text("%lld of %lld", min(max(active, 0), total - 1) + 1, total)
    }

    public static func delay(seconds: Double, coveredUntil: Double) -> Int {
        max(0, Int((seconds - coveredUntil).rounded()))
    }
}
