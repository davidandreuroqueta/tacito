import Foundation

public struct SearchResult: Identifiable, Decodable, Hashable, Sendable {
    public let folder: String
    public let title: String
    public let date: String
    public let durationMin: Int?
    public let app: String?
    public let participants: [String]?
    public let snippet: String?
    public var id: String { folder }

    public init(
        folder: String, title: String, date: String, durationMin: Int?, app: String?, participants: [String]?,
        snippet: String?
    ) {
        self.folder = folder
        self.title = title
        self.date = date
        self.durationMin = durationMin
        self.app = app
        self.participants = participants
        self.snippet = snippet
    }

    private enum CodingKeys: String, CodingKey {
        case folder, title, date, app, participants, snippet
        case durationMin = "duration_min"
    }

    public var hasVoices: Bool {
        FileManager.default.fileExists(atPath: MeetingFiles.url(Voices.fileName, in: URL(fileURLWithPath: folder)).path)
    }
}
