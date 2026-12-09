import Foundation

public struct ParagraphMarks: Equatable, Sendable {
    public private(set) var lines: [String]
    public private(set) var times: [Double]

    public init(text: String = "", at time: Double = 0) {
        lines = text.components(separatedBy: "\n")
        times = lines.map { $0.isEmpty ? ParagraphMarks.noTime : time }
    }

    public init(lines: [String], times: [Double]) {
        precondition(lines.count == times.count)
        self.lines = lines
        self.times = times
    }

    public mutating func update(text: String, at time: Double) {
        let newLines = text.components(separatedBy: "\n")
        guard newLines != lines else { return }
        let (removed, inserted) = ParagraphMarks.changedOffsets(from: lines, to: newLines)
        var newTimes: [Double] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < lines.count || newIndex < newLines.count {
            var removedTimes: [Double] = []
            while oldIndex < lines.count && removed.contains(oldIndex) {
                removedTimes.append(times[oldIndex])
                oldIndex += 1
            }
            var editIndex = 0
            while newIndex < newLines.count && inserted.contains(newIndex) {
                newTimes.append(
                    ParagraphMarks.inheritedTime(
                        line: newLines[newIndex], removedTimes: removedTimes, editIndex: editIndex, now: time))
                editIndex += 1
                newIndex += 1
            }
            if oldIndex < lines.count && newIndex < newLines.count && !removed.contains(oldIndex)
                && !inserted.contains(newIndex)
            {
                newTimes.append(times[oldIndex])
                oldIndex += 1
                newIndex += 1
            } else if oldIndex < lines.count && !removed.contains(oldIndex) && newIndex >= newLines.count {
                oldIndex += 1
            } else if newIndex < newLines.count && !inserted.contains(newIndex) && oldIndex >= lines.count {
                newTimes.append(newLines[newIndex].isEmpty ? ParagraphMarks.noTime : time)
                newIndex += 1
            }
        }
        lines = newLines
        times = newTimes
    }

    private static func changedOffsets(from old: [String], to new: [String]) -> (
        removed: Set<Int>, inserted: Set<Int>
    ) {
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        return (removed, inserted)
    }

    private static func inheritedTime(line: String, removedTimes: [Double], editIndex: Int, now: Double) -> Double {
        if line.isEmpty { return noTime }
        if editIndex < removedTimes.count && removedTimes[editIndex] != noTime { return removedTimes[editIndex] }
        return now
    }

    public static let noTime: Double = -1

    public var paragraphs: [(time: Double, text: String)] {
        zip(times, lines).filter { Notes.hasContent($0.1) }.map { (time: $0.0, text: $0.1) }
    }

    public mutating func shift(_ delta: Double) {
        times = times.map { $0 == ParagraphMarks.noTime ? $0 : max(0, $0 - delta) }
    }

    struct NotesFile: Codable {
        var version = 1
        var paragraphs: [Paragraph]

    }
    struct Paragraph: Codable {
        var time: Double
        var text: String

        enum CodingKeys: String, CodingKey {
            case time = "t"
            case text
        }
    }

    public func json() -> Data {
        let file = NotesFile(
            paragraphs: paragraphs.map { Paragraph(time: ($0.time * 10).rounded() / 10, text: $0.text) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(file)) ?? Data("{}".utf8)
    }

    public static func load(text: String, json: Data?, at time: Double) -> ParagraphMarks {
        let lines = text.components(separatedBy: "\n")
        var saved =
            (json.flatMap { try? JSONDecoder().decode(NotesFile.self, from: LegacyKeys.upgrade(.notes, $0)) }?
                .paragraphs) ?? []
        var times: [Double] = []
        var previous = time
        for line in lines {
            if Notes.hasContent(line), let index = saved.firstIndex(where: { $0.text == line }) {
                previous = saved[index].time
                times.append(previous)
                saved.removeSubrange(0...index)
            } else {
                times.append(line.isEmpty ? ParagraphMarks.noTime : previous)
            }
        }
        return ParagraphMarks(lines: lines, times: times)
    }
}
