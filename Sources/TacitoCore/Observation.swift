import Foundation

public struct Observation: Sendable {
    public var now: Date
    public var withMic: Set<String>
    public var running: Set<String>
    public var meetingHint: Bool
    public var browsers: Set<String>
    public var event: CalendarEventRef?

    public init(
        now: Date, withMic: Set<String>, running: Set<String>, meetingHint: Bool, browsers: Set<String>,
        event: CalendarEventRef? = nil
    ) {
        self.now = now
        self.withMic = withMic
        self.running = running
        self.meetingHint = meetingHint
        self.browsers = browsers
        self.event = event
    }

    public var appInMeeting: String? {
        let native = withMic.subtracting(browsers).sorted()
        if let nativeApp = native.first { return nativeApp }
        if meetingHint { return withMic.intersection(browsers).sorted().first }
        return nil
    }
}
