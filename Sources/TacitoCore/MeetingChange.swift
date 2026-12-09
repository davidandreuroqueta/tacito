import Foundation

public struct CalendarEventRef: Equatable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public init(id: String, title: String, start: Date, end: Date) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
    }
}

public enum MeetingChange {
    public static let endSlack: TimeInterval = 5 * 60

    public static func detect(recorded: CalendarEventRef?, now: CalendarEventRef?, recordingStart: Date) -> String? {
        guard let new = now, new.id != recorded?.id, new.start > recordingStart else { return nil }
        if let recordedEvent = recorded, recordedEvent.end > new.start.addingTimeInterval(endSlack) { return nil }
        let from = recorded.map { "“\($0.title)”" } ?? "no event"
        return "the calendar moves from \(from) to “\(new.title)” (\(new.id))"
    }
}
