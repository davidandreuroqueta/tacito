import Foundation

public struct Turn: Equatable, Sendable, Identifiable {
    public var speaker: String
    public var start: Double
    public var end: Double
    public var text: String
    public var isMe: Bool
    public var track: String?
    public var index = 0
    public var id: Int { index }

    public init(speaker: String, start: Double, end: Double, text: String, isMe: Bool, track: String? = nil) {
        self.speaker = speaker
        self.start = start
        self.end = end
        self.text = text
        self.isMe = isMe
        self.track = track
    }
}

public struct AudioCue: Equatable, Sendable {
    public var file: String
    public var start: Double
    public var seconds: Double
}

public enum MeetingTranscript {
    public static let fileName = "transcript.json"
    public static let paletteSize = 6
    public static let lead = 0.3
    public static let tail = 0.6

    public static func lines(_ data: Data, me: String) -> [Turn] {
        let upgraded = LegacyKeys.upgrade(.transcript, data)
        guard let rows = (try? JSONSerialization.jsonObject(with: upgraded)) as? [Any] else { return [] }
        return rows.compactMap { row in
            guard let line = row as? [String: Any], let start = number(line["start"]),
                let text = line["text"] as? String
            else { return nil }
            let voice = line["voice"] as? String
            let name = ((line["speaker"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            return Turn(
                speaker: name.isEmpty ? (voice ?? "") : name, start: start,
                end: max(number(line["end"]) ?? start, start),
                text: text.trimmingCharacters(in: .whitespacesAndNewlines), isMe: name == me,
                track: line["track"] as? String)
        }
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }

    public static func read(_ data: Data, me: String) -> [Turn] { turns(lines(data, me: me)) }

    public static func turns(_ lines: [Turn]) -> [Turn] {
        var merged: [Turn] = []
        for line in lines where !line.text.isEmpty {
            if let last = merged.last, last.speaker == line.speaker, last.track == line.track {
                merged[merged.count - 1].text = last.text + " " + line.text
                merged[merged.count - 1].end = max(last.end, line.end)
            } else {
                var turn = line
                turn.index = merged.count
                merged.append(turn)
            }
        }
        return merged
    }

    public static func track(of turn: Turn, files: [String]) -> String? {
        var order: [String] = []
        if let track = turn.track { order.append(track) }
        order += turn.isMe ? ["me", "room", "others"] : ["others", "room", "me"]
        for track in order {
            if let file = Voices.audio(track: track, files: files) { return file }
        }
        return nil
    }

    public static func cue(for turn: Turn, files: [String]) -> AudioCue? {
        guard let file = track(of: turn, files: files) else { return nil }
        let start = start(of: turn)
        return AudioCue(file: file, start: start, seconds: max(turn.end + tail - start, 1))
    }

    public static func line(at seconds: Double, in lines: [Turn]) -> Turn? {
        let spoken = lines.filter { !$0.text.isEmpty }
        if let inside = spoken.filter({ $0.start <= seconds && seconds <= $0.end }).max(by: { $0.start < $1.start }) {
            return inside
        }
        return spoken.min { abs($0.start - seconds) < abs($1.start - seconds) }
    }

    public static func turn(at seconds: Double, in turns: [Turn]) -> Int? {
        let begun = turns.filter { $0.start <= seconds }
        let speaking = begun.filter { seconds <= $0.end }.max { $0.start < $1.start }
        return (speaking ?? begun.max { $0.end < $1.end })?.index
    }

    public static func start(of turn: Turn) -> Double { max(0, turn.start - lead) }

    public static func audioFiles(_ files: [String]) -> [String] {
        MeetingFiles.tracks.compactMap { Voices.audio(track: $0, files: files) }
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
