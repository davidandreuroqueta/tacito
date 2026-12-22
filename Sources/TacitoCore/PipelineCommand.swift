import Foundation

public struct CommandFailure: Error, Equatable, Sendable, EnglishDescribable {
    public let message: String
    public let english: String

    public init(_ verbatim: String) { self.init(Phrase(verbatim: verbatim)) }

    public init(_ phrase: Phrase) {
        message = phrase.text
        english = phrase.english
    }

    public static func == (left: CommandFailure, right: CommandFailure) -> Bool { left.message == right.message }
}

public enum PipelineBudget {
    public static let search: Double = 60
    public static let list: Double = 60
    public static let pending: Double = 60
    public static let plugins: Double = 20
    public static let meetingSend: Double = 180
    public static let notes: Double = 120
    public static let index: Double = 300
    public static let nameVoices: Double = 900
    public static let importMeeting: Double = 1800
    public static let process: Double = 8 * 3600
    public static let memoryProbe: Double = 10
}

public enum PipelineCommand {
    public static let maxOutput = 2_000_000
    public static let fromInput = "-"

    public static func invocation(_ arguments: [String]) -> [String] { ["-I", "-m", "tacito"] + arguments }

    public static func parse<T: Decodable>(_ type: T.Type, output: String, code: Int32) -> Result<T, CommandFailure> {
        guard output.utf8.count <= maxOutput else { return .failure(CommandFailure(L10n.phrase("output too long"))) }
        for line in output.split(whereSeparator: \.isNewline).reversed() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8),
                let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { continue }
            guard answer["ok"] as? Bool == true else {
                return .failure(CommandFailure(reason(answer)))
            }
            do {
                let body = try JSONSerialization.data(withJSONObject: answer)
                return .success(try JSONDecoder().decode(T.self, from: body))
            } catch {
                return .failure(CommandFailure(L10n.phrase("answer in another format: %@", error.localizedDescription)))
            }
        }
        let tail = output.trimmingCharacters(in: .whitespacesAndNewlines).suffix(200)
        return .failure(
            CommandFailure(
                tail.isEmpty
                    ? L10n.phrase("the pipeline finished with code %d without answering", code)
                    : L10n.phrase("code %d: %@", code, String(tail))))
    }

    static func reason(_ answer: [String: Any]) -> Phrase {
        if let error = answer["error"] as? String, !error.isEmpty {
            return Phrase(text: error, english: answer["error_en"] as? String ?? error)
        }
        let errors = (answer["errors"] as? [[String: Any]] ?? []).compactMap { $0["error"] as? String }
        return errors.isEmpty
            ? L10n.phrase("the pipeline did not say why") : Phrase(verbatim: errors.joined(separator: "; "))
    }

    public static func read<T: Decodable>(_ type: T.Type, _ data: Data, maxBytes: Int = 1_000_000) -> T? {
        guard data.count <= maxBytes else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
