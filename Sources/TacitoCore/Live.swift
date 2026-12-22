import Foundation

public enum Live {
    public static let folder = MeetingFiles.liveDirectory
    public static let answersFile = "live/answers.jsonl"
    public static let summaryFile = MeetingFiles.summaryMarkdown
    public static let backgroundInterval: Double = 180
    public static let recordingBackgroundInterval: Double = 60
    public static let panelInterval: Double = 180
    public static let budget: Double = 120
    public static let minFreeMemory = 25

    public static func arguments(folder: String, mode: LiveMode) -> [String] {
        ["live", folder, "--mode", mode.rawValue] + (mode == .free ? ["--question", PipelineCommand.fromInput] : [])
    }

    public static func input(mode: LiveMode, question: String?) -> Data? {
        mode == .free ? question.map(Assistant.input) : nil
    }

    public static func readAnswers(_ data: Data) -> [LiveAnswer] {
        lines(data, as: LiveAnswer.self, kind: .liveAnswer).reversed()
    }

    static func lines<T: Decodable>(_ data: Data, as type: T.Type, kind: LegacyKeys.Kind) -> [T] {
        String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).compactMap { line in
            try? JSONDecoder().decode(T.self, from: LegacyKeys.upgrade(kind, Data(line.utf8)))
        }
    }

    public static func quote(_ answer: LiveAnswer) -> String {
        var head = "> **\(answer.title)**"
        if let atSeconds = answer.atSeconds { head += " · \(WindowRules.duration(atSeconds))" }
        let body = answer.answer.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { "> " + $0 }
        return ([head] + body).joined(separator: "\n")
    }

    public static func insertion(quote: String, after text: String) -> String {
        if text.isEmpty { return quote + "\n" }
        var separator = ""
        if !text.hasSuffix("\n") { separator = "\n\n" } else if !text.hasSuffix("\n\n") { separator = "\n" }
        return separator + quote + "\n"
    }

    public enum Line: Equatable, Sendable {
        case group(String)
        case bullet(String, level: Int)
        case paragraph(String)
    }

    public static func lines(_ markdown: String) -> [Line] {
        markdown.split(whereSeparator: \.isNewline).compactMap { raw in
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.count
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            if line.hasPrefix("#") {
                return .group(strip(String(line.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
            }
            for marker in ["- [ ] ", "- [x] ", "- ", "* ", "• "] where line.hasPrefix(marker) {
                line = String(line.dropFirst(marker.count))
                return .bullet(strip(line), level: indent >= 2 ? 1 : 0)
            }
            if line.hasPrefix("**"), line.hasSuffix("**") || line.hasSuffix("**:"), line.count > 4,
                !line.dropFirst(2).dropLast(line.hasSuffix(":") ? 3 : 2).contains("**")
            {
                return .group(strip(line).trimmingCharacters(in: CharacterSet(charactersIn: ":")))
            }
            if line.hasSuffix(":"), line.count <= 40, !line.contains(". ") {
                return .group(String(line.dropLast()))
            }
            return .paragraph(strip(line))
        }
    }

    static func strip(_ text: String) -> String { text.replacingOccurrences(of: "**", with: "") }

    public static func freeMemory(_ output: String) -> Int? {
        guard let line = output.split(whereSeparator: \.isNewline).last(where: { $0.contains("free percentage") }),
            let percentage = line.split(separator: ":").last
        else { return nil }
        return Int(
            percentage.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "%")))
    }
}
