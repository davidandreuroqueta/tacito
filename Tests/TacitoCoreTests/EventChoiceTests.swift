import XCTest

@testable import TacitoCore

final class EventChoiceTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ id: String, _ title: String, from start: Double, to end: Double) -> CalendarEventRef {
        CalendarEventRef(
            id: id, title: title, start: origin.addingTimeInterval(start), end: origin.addingTimeInterval(end))
    }

    private func clock(_ date: Date) -> String { "t\(Int(date.timeIntervalSince(origin) / 60))" }

    func testOverlappingEventsComeFirstAndACallOutsideTheCalendarIsAlwaysOffered() {
        let checkIn = event("check-in", "Weekly check-in", from: 0, to: 1800)
        let rollout = event("rollout", "Rollout review", from: 0, to: 3600)
        XCTAssertEqual(
            EventChoice.options(candidates: [checkIn, rollout]), [.event(checkIn), .event(rollout), .noEvent])
        XCTAssertEqual(EventChoice.options(candidates: []), [.noEvent])
    }

    func testTheSameEventIsListedOnce() {
        let checkIn = event("check-in", "Weekly check-in", from: 0, to: 1800)
        XCTAssertEqual(EventChoice.options(candidates: [checkIn, checkIn]), [.event(checkIn), .noEvent])
        XCTAssertEqual(EventChoice.distinct(["a", "b", "a", "c"], id: { $0 }), ["a", "b", "c"])
    }

    func testLabelsShowTheTimeAndTheTitle() {
        let rollout = event("rollout", "Rollout review", from: 0, to: 3600)
        XCTAssertEqual(EventChoice.event(rollout).label(time: clock), "t0–t60 · Rollout review")
        XCTAssertEqual(
            EventChoice.noEvent.label(time: clock), L10n.text("Another call (no calendar event)"))
        XCTAssertEqual(EventChoice.event(rollout).reference, rollout)
        XCTAssertNil(EventChoice.noEvent.reference)
    }

    func testACallWithoutEventIsNamedAfterTheAppAndTheTime() {
        XCTAssertEqual(EventChoice.untitled(app: "Teams", start: origin, time: clock), "Teams t0")
        XCTAssertEqual(
            EventChoice.untitled(app: nil, start: origin, time: clock), "\(L10n.text("Meeting")) t0")
    }

    private let wrongEvent: [String: Any] = [
        "id": "check-in", "title": "Weekly check-in", "participants": ["Ana Ruiz", "Leo Park"],
    ]

    private var recordedMeta: [String: Any] {
        MeetingMeta.initial(
            title: "Weekly check-in", app: "Teams", event: wrongEvent, kind: .meeting,
            start: "2026-12-15T17:00:22+01:00"
        ).merging(["state": "summarized", "duration_s": 1022]) { $1 }
    }

    func testReassigningTakesTheTitleAndThePeopleOfTheRightEvent() {
        let rightEvent: [String: Any] = [
            "id": "rollout", "title": "Rollout review", "participants": ["Mia Chen", "Tom Ito"],
        ]
        let meta = MeetingMeta.reassigned(recordedMeta, title: "Rollout review", event: rightEvent)
        XCTAssertEqual(meta["title"] as? String, "Rollout review")
        XCTAssertEqual(meta["title_source"] as? String, "calendar")
        XCTAssertEqual(meta["participants"] as? [String], ["Mia Chen", "Tom Ito"])
        XCTAssertEqual((meta["event"] as? [String: Any])?["id"] as? String, "rollout")
        XCTAssertEqual(meta["state"] as? String, "summarized")
        XCTAssertEqual(meta["duration_s"] as? Int, 1022)
        XCTAssertEqual(meta["start"] as? String, "2026-12-15T17:00:22+01:00")
    }

    func testReassigningToACallOutsideTheCalendarDropsTheEvent() {
        let meta = MeetingMeta.reassigned(recordedMeta, title: "Teams 17:00", event: nil)
        XCTAssertEqual(meta["title"] as? String, "Teams 17:00")
        XCTAssertEqual(meta["title_source"] as? String, "app")
        XCTAssertEqual(meta["participants"] as? [String], [])
        XCTAssertNil(meta["event"])
        XCTAssertEqual(meta["app"] as? String, "Teams")
    }

    func testAClearedBriefHasNothingOfTheOldEvent() throws {
        XCTAssertNil(Before.cleared(nil))
        let old = Data(#"{"ok": true, "brief_md": "**Last time**: rollout", "goals": ["Close the rollout"]}"#.utf8)
        let brief = try XCTUnwrap(Before.cleared(old).flatMap(Before.read))
        XCTAssertEqual(brief.briefMd, "")
        XCTAssertEqual(brief.goals, [])
        XCTAssertEqual(brief.previous, [])
        XCTAssertEqual(brief.openTasks, [])
    }

    func testTheChosenEventIsNotTakenForAMeetingChange() {
        let origin = Date(timeIntervalSince1970: 1_000_000)
        let wrong = CalendarEventRef(
            id: "check-in", title: "Weekly check-in", start: origin, end: origin.addingTimeInterval(1800))
        let right = CalendarEventRef(
            id: "rollout", title: "Rollout review", start: origin.addingTimeInterval(60),
            end: origin.addingTimeInterval(3600))
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.changeRecordingEvent(right)
        XCTAssertNil(machine.recordingEvent)
        machine.startRecording(now: origin, app: "Teams", event: wrong)
        machine.changeRecordingEvent(right)
        XCTAssertEqual(machine.recordingEvent, right)
        func tick(_ second: Double, _ withMic: Set<String>) -> [DetectionAction] {
            machine.tick(
                Observation(
                    now: origin.addingTimeInterval(second), withMic: withMic, running: ["Teams"], meetingHint: false,
                    browsers: [], event: right))
        }
        XCTAssertEqual(tick(300, []), [])
        XCTAssertEqual(tick(304, ["Teams"]), [])
        XCTAssertEqual(machine.phase, .recording)
        machine.changeRecordingEvent(nil)
        XCTAssertNil(machine.recordingEvent)
        XCTAssertEqual(machine.phase, .recording)
    }

    func testAnEventTheUserTurnedDownIsNotTakenForAMeetingChange() {
        let origin = Date(timeIntervalSince1970: 1_000_000)
        let later = CalendarEventRef(
            id: "standup", title: "Standup", start: origin.addingTimeInterval(120), end: origin.addingTimeInterval(1800)
        )
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.startRecording(now: origin, app: "Teams", event: later)
        machine.changeRecordingEvent(nil)
        XCTAssertEqual(machine.eventsToSkip, ["standup"])
        func tick(_ second: Double, _ withMic: Set<String>) -> [DetectionAction] {
            machine.tick(
                Observation(
                    now: origin.addingTimeInterval(second), withMic: withMic, running: ["Teams"], meetingHint: false,
                    browsers: [], event: later))
        }
        XCTAssertEqual(tick(300, []), [])
        XCTAssertEqual(tick(304, ["Teams"]), [])
        XCTAssertEqual(machine.phase, .recording)
    }

    func testEventsPassedOverWhenAskingAreSkippedButTheChosenOneIsNot() {
        let origin = Date(timeIntervalSince1970: 1_000_000)
        let chosen = CalendarEventRef(
            id: "rollout", title: "Rollout", start: origin, end: origin.addingTimeInterval(3600))
        var machine = DetectionMachine()
        machine.startRecording(now: origin, app: "Teams", event: chosen, dismissed: ["check-in", "rollout"])
        XCTAssertEqual(machine.dismissedEvents, ["check-in"])
        XCTAssertEqual(machine.eventsToSkip, ["check-in", "rollout"])
        machine.changeRecordingEvent(
            CalendarEventRef(id: "check-in", title: "Check-in", start: origin, end: origin.addingTimeInterval(1800)))
        XCTAssertEqual(machine.dismissedEvents, ["rollout"])
        machine.stopManually(meetingContinues: false)
        XCTAssertEqual(machine.eventsToSkip, [])
    }
}
