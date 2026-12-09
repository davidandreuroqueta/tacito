import Foundation

public struct PersonMeeting: Codable, Equatable, Hashable, Sendable {
    public var folder: String
    public var date: String
    public var title: String

    public init(folder: String, date: String, title: String) {
        self.folder = folder
        self.date = date
        self.title = title
    }
}

public struct PersonProfile: Codable, Equatable, Sendable {
    public var name: String
    public var seenAs: [String]
    public var totalMeetings: Int
    public var first: String?
    public var last: String?
    public var meetings: [PersonMeeting]
    public var openTasks: [OpenTask]

    enum CodingKeys: String, CodingKey {
        case name, first, last, meetings
        case seenAs = "seen_as"
        case totalMeetings = "total_meetings"
        case openTasks = "open_tasks"
    }

    public init(
        name: String, seenAs: [String], totalMeetings: Int, first: String?, last: String?,
        meetings: [PersonMeeting], openTasks: [OpenTask]
    ) {
        self.name = name
        self.seenAs = seenAs
        self.totalMeetings = totalMeetings
        self.first = first
        self.last = last
        self.meetings = meetings
        self.openTasks = openTasks
    }
}
