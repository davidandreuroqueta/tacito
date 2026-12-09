import Foundation

public enum MeetingMeta {
    public enum Kind: String, Sendable {
        case meeting
        case notes
    }

    public enum State: String, Sendable, CaseIterable {
        case recording, recorded, transcribed, summarized, notes, error

        public var isProcessed: Bool { self == .transcribed || self == .summarized }
    }

    public struct Recording: @unchecked Sendable {
        public var duration: Double
        public var microphoneDevices: [String]
        public var systemSources: [String]
        public var incidents: [String]
        public var insertedSilence: [String: Double]
        public var screen: [String: Any]?
        public var hasNotes: Bool

        public init(
            duration: Double, microphoneDevices: [String], systemSources: [String], incidents: [String],
            insertedSilence: [String: Double], screen: [String: Any]?, hasNotes: Bool
        ) {
            self.duration = duration
            self.microphoneDevices = microphoneDevices
            self.systemSources = systemSources
            self.incidents = incidents
            self.insertedSilence = insertedSilence
            self.screen = screen
            self.hasNotes = hasNotes
        }
    }

    public static func initial(title: String, app: String?, event: [String: Any]?, kind: Kind, start: String)
        -> [String: Any]
    {
        var meta: [String: Any] = [
            "version": LegacyKeys.metaVersion,
            "title": title,
            "title_source": event != nil ? "calendar" : "app",
            "start": start,
            "app": kind == .notes ? "Notes" : (app ?? "manual"),
            "state": (kind == .notes ? State.notes : State.recording).rawValue,
            "kind": kind.rawValue,
            "participants": event?["participants"] as? [String] ?? [],
        ]
        if let event { meta["event"] = event }
        return meta
    }

    public static func closing(_ meta: [String: Any], result: Recording, end: String) -> [String: Any] {
        var closed = meta
        closed["end"] = end
        closed["duration_s"] = Int(result.duration.rounded())
        closed["state"] = State.recorded.rawValue
        closed["microphone"] = result.microphoneDevices
        closed["meeting_audio"] = result.systemSources
        closed["incidents"] = result.incidents
        closed["inserted_silence_s"] = result.insertedSilence.mapValues { ($0 * 10).rounded() / 10 }
        if let screen = result.screen { closed["screen"] = screen }
        closed["notes"] = result.hasNotes
        return closed
    }

    public static func asNote(_ meta: [String: Any], duration: Double, end: String) -> [String: Any] {
        var note = meta
        note["kind"] = Kind.notes.rawValue
        note["state"] = State.notes.rawValue
        note["end"] = end
        note["duration_s"] = Int(duration.rounded())
        note["warnings"] = [L10n.text("recording discarded: notes kept")]
        return note
    }

    public static func event(
        id: String, title: String, start: String, end: String, participants: [String],
        calendar: String, organizer: String?, url: String?, attendees: [Attendee]
    ) -> [String: Any] {
        var event: [String: Any] = [
            "title": title, "start": start, "end": end, "participants": participants,
            "calendar": calendar, "id": id,
        ]
        if let organizer { event["organizer"] = organizer }
        if let url { event["url"] = url }
        event["attendees"] = attendees.map { ["name": $0.name, "email": $0.email ?? NSNull()] as [String: Any] }
        return event
    }

    public static func screen(file: String, offset: Double, frames: Int, source: String, megabytes: Int) -> [String:
        Any]
    {
        ["file": file, "offset_s": (offset * 100).rounded() / 100, "frames": frames, "source": source, "mb": megabytes]
    }
}
