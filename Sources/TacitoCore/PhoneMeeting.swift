import Foundation

public struct ImportedMeeting: Equatable, Sendable {
    public let folder: String
    public let title: String

    public init(folder: String, title: String) {
        self.folder = folder
        self.title = title
    }
}

public enum PhoneImportOutcome: Equatable, Sendable {
    case imported(ImportedMeeting)
    case alreadyThere(ImportedMeeting)
    case anotherKindOfFile
    case failed(Phrase)

    public var meeting: ImportedMeeting? {
        switch self {
        case .imported(let meeting), .alreadyThere(let meeting): return meeting
        case .anotherKindOfFile, .failed: return nil
        }
    }
}

public enum PhoneMeeting {
    public static let fileExtension = "tacito"
    public static let typeIdentifier = "io.github.davidandreuroqueta.tacito.meeting"
    static let anotherKindOfFile = "not_a_phone_meeting"

    private struct Answer: Decodable {
        var folder: String?
        var title: String?
        var error: String?
        var errorEn: String?
        var reason: String?
        var alreadyImported: Bool?

        enum CodingKeys: String, CodingKey {
            case folder, title, error, reason
            case errorEn = "error_en"
            case alreadyImported = "already_imported"
        }
    }

    public static func isMeeting(_ file: URL) -> Bool {
        file.isFileURL && file.pathExtension.lowercased() == fileExtension
    }

    public static func arguments(file: String) -> [String] { ["import", file] }

    public static func outcome(output: String, code: Int32) -> PhoneImportOutcome {
        let last = output.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(last.utf8)) else {
            return .failed(L10n.phrase("the pipeline finished with code %d without answering", code))
        }
        if let folder = answer.folder {
            let title = answer.title ?? URL(fileURLWithPath: folder).lastPathComponent
            let meeting = ImportedMeeting(folder: folder, title: title)
            return answer.alreadyImported == true ? .alreadyThere(meeting) : .imported(meeting)
        }
        if answer.reason == anotherKindOfFile { return .anotherKindOfFile }
        guard let error = answer.error else { return .failed(L10n.phrase("the pipeline did not say why")) }
        return .failed(Phrase(text: error, english: answer.errorEn ?? error))
    }
}
