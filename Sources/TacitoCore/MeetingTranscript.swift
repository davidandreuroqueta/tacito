import Foundation

public struct Turn: Equatable, Sendable, Identifiable {
    public var speaker: String
    public var start: Double
    public var text: String
    public var isMe: Bool
    public var id: Double { start }

    public init(speaker: String, start: Double, text: String, isMe: Bool) {
        self.speaker = speaker
        self.start = start
        self.text = text
        self.isMe = isMe
    }
}

public enum MeetingTranscript {
    public static let fileName = "transcript.json"
    public static let paletteSize = 6

    private struct Line: Decodable {
        let start: Double
        let speaker: String
        let text: String
        let voice: String?
    }

    public static func read(_ data: Data, me: String) -> [Turn] {
        guard let lines = try? JSONDecoder().decode([Line].self, from: data) else { return [] }
        return turns(
            lines.map { line in
                let name = line.speaker.trimmingCharacters(in: .whitespaces)
                return Turn(
                    speaker: name.isEmpty ? (line.voice ?? "") : name, start: line.start,
                    text: line.text.trimmingCharacters(in: .whitespacesAndNewlines), isMe: name == me)
            })
    }

    public static func turns(_ lines: [Turn]) -> [Turn] {
        var merged: [Turn] = []
        for line in lines where !line.text.isEmpty {
            if let last = merged.last, last.speaker == line.speaker {
                merged[merged.count - 1].text = last.text + " " + line.text
            } else {
                merged.append(line)
            }
        }
        return merged
    }

    public static func speakers(_ turns: [Turn]) -> [String] {
        var seen: [String] = []
        for turn in turns where !seen.contains(turn.speaker) { seen.append(turn.speaker) }
        return seen
    }

    public static func colorIndex(of speaker: String, isMe: Bool) -> Int {
        guard !isMe else { return 0 }
        let sum = speaker.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7FFF_FFFF }
        return 1 + sum % (paletteSize - 1)
    }

    public static func matching(_ turns: [Turn], query: String) -> [Turn] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return turns }
        return turns.filter {
            $0.text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || $0.speaker.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}
