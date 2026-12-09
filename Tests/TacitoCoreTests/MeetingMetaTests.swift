import XCTest

@testable import TacitoCore

final class MeetingMetaTests: XCTestCase {
    private static let samples = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("ContractSamples")

    private let event = MeetingMeta.event(
        id: "E-1", title: "Acme quarterly review", start: "2026-12-02T10:00:00+01:00", end: "2026-12-02T10:30:00+01:00",
        participants: ["Alice Martin", "Sam Taylor"], calendar: "Work", organizer: "Alice Martin",
        url: "https://meet.example/acme",
        attendees: [
            Attendee(name: "Alice Martin", email: "alice.martin@acme.example"),
            Attendee(name: "Sam Taylor", email: nil),
        ])

    private var recording: MeetingMeta.Recording {
        MeetingMeta.Recording(
            duration: 59.6, microphoneDevices: ["MacBook Pro Microphone"], systemSources: ["Microsoft Teams"],
            incidents: [],
            insertedSilence: ["me": 0, "others": 0.24],
            screen: MeetingMeta.screen(
                file: "screen.mp4", offset: 0.404, frames: 12, source: "Display 1", megabytes: 3),
            hasNotes: true)
    }

    override func tearDown() { L10n.language = nil }

    func testDiscardedRecordingWarningFollowsTheInterfaceLanguage() {
        let meta = MeetingMeta.initial(
            title: "T", app: nil, event: nil, kind: .meeting, start: "2026-12-02T10:00:00+01:00")
        L10n.language = "en"
        XCTAssertEqual(
            MeetingMeta.asNote(meta, duration: 12, end: "e")["warnings"] as? [String],
            ["recording discarded: notes kept"])
        L10n.language = "es"
        XCTAssertEqual(
            MeetingMeta.asNote(meta, duration: 12, end: "e")["warnings"] as? [String],
            ["grabación descartada: se conservan las notas"])
    }

    func testInitialMeta() {
        let meta = MeetingMeta.initial(
            title: "Acme quarterly review", app: "Teams", event: event, kind: .meeting,
            start: "2026-12-02T10:00:00+01:00")
        XCTAssertEqual(meta["version"] as? Int, 3)
        XCTAssertEqual(meta["state"] as? String, "recording")
        XCTAssertEqual(meta["kind"] as? String, "meeting")
        XCTAssertEqual(meta["title_source"] as? String, "calendar")
        XCTAssertEqual(meta["app"] as? String, "Teams")
        XCTAssertEqual(meta["participants"] as? [String], ["Alice Martin", "Sam Taylor"])
        let ownKeys: Set<String> = [
            "version", "title", "title_source", "start", "app", "state", "kind", "participants",
        ]
        XCTAssertEqual(Set(meta.keys), ownKeys.union(["event"]))
    }

    func testInitialMetaWithoutEventOrApp() {
        let meta = MeetingMeta.initial(
            title: "Teams 10:30", app: nil, event: nil, kind: .meeting, start: "2026-12-02T10:30:00+01:00")
        XCTAssertEqual(meta["title_source"] as? String, "app")
        XCTAssertEqual(meta["app"] as? String, "manual")
        XCTAssertEqual(meta["participants"] as? [String], [])
        XCTAssertNil(meta["event"])
    }

    func testInitialMetaOfALooseNote() {
        let meta = MeetingMeta.initial(
            title: "Ideas", app: "Teams", event: nil, kind: .notes, start: "2026-12-02T09:00:00+01:00")
        XCTAssertEqual(meta["state"] as? String, "notes")
        XCTAssertEqual(meta["kind"] as? String, "notes")
        XCTAssertEqual(meta["app"] as? String, "Notes")
    }

    func testInitialMetaMatchesSample() throws {
        let initial = MeetingMeta.initial(
            title: "Acme quarterly review", app: "Teams", event: event, kind: .meeting,
            start: "2026-12-02T10:00:00+01:00")
        let closed = MeetingMeta.closing(initial, result: recording, end: "2026-12-02T10:01:00+01:00")
        let sample = try Data(contentsOf: Self.samples.appendingPathComponent("meta.created.json"))
        XCTAssertEqual(KeyPaths.of(closed), try KeyPaths.of(sample))
        XCTAssertTrue(KeyPaths.of(initial).isSubset(of: try KeyPaths.of(sample)))
    }

    func testClosingMeta() {
        let initial = MeetingMeta.initial(
            title: "Acme", app: "Teams", event: nil, kind: .meeting, start: "2026-12-02T10:00:00+01:00")
        let meta = MeetingMeta.closing(initial, result: recording, end: "2026-12-02T10:01:00+01:00")
        XCTAssertEqual(meta["state"] as? String, "recorded")
        XCTAssertEqual(meta["end"] as? String, "2026-12-02T10:01:00+01:00")
        XCTAssertEqual(meta["duration_s"] as? Int, 60)
        XCTAssertEqual(meta["microphone"] as? [String], ["MacBook Pro Microphone"])
        XCTAssertEqual(meta["meeting_audio"] as? [String], ["Microsoft Teams"])
        XCTAssertEqual(meta["incidents"] as? [String], [])
        XCTAssertEqual(meta["inserted_silence_s"] as? [String: Double], ["me": 0, "others": 0.2])
        XCTAssertEqual(meta["notes"] as? Bool, true)
        let screen = meta["screen"] as? [String: Any]
        XCTAssertEqual(screen?["file"] as? String, "screen.mp4")
        XCTAssertEqual(screen?["offset_s"] as? Double, 0.4)
        XCTAssertEqual(meta["title"] as? String, "Acme")
    }

    func testClosingWithoutScreenKeepsUnknownKeys() {
        var result = recording
        result.screen = nil
        result.hasNotes = false
        let meta = MeetingMeta.closing(
            ["title": "Acme", "mi_campo": 7], result: result, end: "2026-12-02T10:01:00+01:00")
        XCTAssertNil(meta["screen"])
        XCTAssertEqual(meta["notes"] as? Bool, false)
        XCTAssertEqual(meta["mi_campo"] as? Int, 7)
    }

    func testDiscardedRecordingBecomesANote() {
        let initial = MeetingMeta.initial(
            title: "Acme", app: "Teams", event: nil, kind: .meeting, start: "2026-12-02T10:00:00+01:00")
        let meta = MeetingMeta.asNote(initial, duration: 12.4, end: "2026-12-02T10:00:12+01:00")
        XCTAssertEqual(meta["state"] as? String, "notes")
        XCTAssertEqual(meta["kind"] as? String, "notes")
        XCTAssertEqual(meta["duration_s"] as? Int, 12)
        XCTAssertEqual(meta["end"] as? String, "2026-12-02T10:00:12+01:00")
        XCTAssertEqual((meta["warnings"] as? [String])?.count, 1)
        XCTAssertEqual(meta["app"] as? String, "Teams")
    }

    func testEmptyTitleBecomesMeeting() {
        XCTAssertEqual(FolderNames.clean("   "), "Meeting")
    }
}
