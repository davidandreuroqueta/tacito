import XCTest

@testable import TacitoCore

final class DetectionTests: XCTestCase {
    let origin = Date(timeIntervalSince1970: 1_000_000)
    func observation(_ second: Double, withMic: Set<String> = [], running: Set<String> = ["Teams"], hint: Bool = false)
        -> Observation
    {
        Observation(
            now: origin.addingTimeInterval(second), withMic: withMic, running: running, meetingHint: hint,
            browsers: ["Navegador"])
    }

    func testAsksAfterNSecondsAndNeverRecordsByItself() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        XCTAssertEqual(machine.tick(observation(0, withMic: ["Teams"])), [])
        XCTAssertEqual(machine.tick(observation(2, withMic: ["Teams"])), [])
        XCTAssertEqual(machine.tick(observation(6, withMic: ["Teams"])), [.ask(app: "Teams")])
        for second in stride(from: 8.0, to: 600, by: 2) {
            XCTAssertEqual(machine.tick(observation(second, withMic: ["Teams"])), [])
        }
        XCTAssertEqual(machine.phase, .asking)
    }

    func testMeetingEndStopsByItself() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        _ = machine.tick(observation(0, withMic: ["Teams"]))
        _ = machine.tick(observation(6, withMic: ["Teams"]))
        machine.startRecording(now: origin.addingTimeInterval(7), app: "Teams")
        XCTAssertEqual(machine.tick(observation(100, withMic: [])), [])
        XCTAssertEqual(machine.tick(observation(110, withMic: ["Teams"])), [])
        XCTAssertEqual(machine.tick(observation(200, withMic: [])), [])
        XCTAssertEqual(machine.tick(observation(221, withMic: [])), [.stop(reason: .meetingEnded)])
        XCTAssertEqual(machine.phase, .free)
    }

    func testCountdownForTheWidget() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.startRecording(now: origin, app: "Teams")
        _ = machine.tick(observation(10, withMic: ["Teams"]))
        XCTAssertNil(machine.secondsUntilStop(now: origin.addingTimeInterval(10)))
        _ = machine.tick(observation(100, withMic: []))
        XCTAssertEqual(machine.secondsUntilStop(now: origin.addingTimeInterval(105)), 15)
        _ = machine.tick(observation(108, withMic: ["Teams"]))
        XCTAssertNil(machine.secondsUntilStop(now: origin.addingTimeInterval(108)))
        _ = machine.tick(observation(200, withMic: [], running: []))
        XCTAssertEqual(machine.secondsUntilStop(now: origin.addingTimeInterval(202)), 3)
    }

    func testClosedTeamsEndsSooner() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.startRecording(now: origin, app: "Teams")
        XCTAssertEqual(machine.tick(observation(10, withMic: [], running: [])), [])
        XCTAssertEqual(machine.tick(observation(16, withMic: [], running: [])), [.stop(reason: .meetingEnded)])
    }

    func testIgnoreDoesNotAskAgainUntilTheNext() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        _ = machine.tick(observation(0, withMic: ["Teams"]))
        _ = machine.tick(observation(6, withMic: ["Teams"]))
        machine.ignore()
        XCTAssertEqual(machine.tick(observation(60, withMic: ["Teams"])), [])
        XCTAssertEqual(machine.tick(observation(70, withMic: [])), [])
        XCTAssertEqual(machine.tick(observation(95, withMic: [])), [])
        XCTAssertEqual(machine.phase, .free)
        _ = machine.tick(observation(100, withMic: ["Teams"]))
        XCTAssertEqual(machine.tick(observation(106, withMic: ["Teams"])), [.ask(app: "Teams")])
    }

    func testWithdrawsPromptIfHangsUpFirst() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        _ = machine.tick(observation(0, withMic: ["Teams"]))
        _ = machine.tick(observation(6, withMic: ["Teams"]))
        XCTAssertEqual(machine.tick(observation(10, withMic: [])), [])
        XCTAssertEqual(machine.tick(observation(31, withMic: [])), [.withdrawPrompt])
    }

    func testBrowserNeedsHint() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        _ = machine.tick(observation(0, withMic: ["Navegador"]))
        XCTAssertEqual(machine.tick(observation(10, withMic: ["Navegador"])), [])
        XCTAssertEqual(machine.phase, .free)
        _ = machine.tick(observation(12, withMic: ["Navegador"], hint: true))
        XCTAssertEqual(machine.tick(observation(18, withMic: ["Navegador"], hint: true)), [.ask(app: "Navegador")])
    }

    func testMaxDuration() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20, maxHours: 1)
        machine.startRecording(now: origin)
        XCTAssertEqual(machine.tick(observation(3599, withMic: [])), [])
        XCTAssertEqual(machine.tick(observation(3601, withMic: [])), [.stop(reason: .maxDuration)])
    }

    func event(_ id: String, _ start: Double, _ end: Double) -> CalendarEventRef {
        CalendarEventRef(
            id: id, title: id, start: origin.addingTimeInterval(start), end: origin.addingTimeInterval(end))
    }
    func observation(_ second: Double, withMic: Set<String>, _ event: CalendarEventRef?) -> Observation {
        var result = observation(second, withMic: withMic)
        result.event = event
        return result
    }

    func testMeetingChangeCutsAndAsksForTheNewOne() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        let recorded = event("planner", -60, 1740)
        let next = event("agentforce", 1740, 3540)
        machine.startRecording(now: origin, app: "Teams", event: recorded)
        XCTAssertEqual(machine.tick(observation(1700, withMic: ["Teams"], recorded)), [])
        XCTAssertEqual(machine.tick(observation(1793, withMic: [], next)), [])
        XCTAssertEqual(
            machine.tick(observation(1795, withMic: ["Teams"], next)),
            [.stop(reason: .meetingChanged), .ask(app: "Teams")])
        XCTAssertEqual(machine.phase, .asking)
        XCTAssertNotNil(machine.lastChange)
        XCTAssertTrue(machine.lastChange!.contains("agentforce"))
        XCTAssertEqual(machine.tick(observation(1800, withMic: ["Teams"], next)), [])
        XCTAssertEqual(machine.phase, .asking)
    }

    func testHeadphoneSwitchInSameMeetingDoesNotCut() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        let recorded = event("a", 0, 3600)
        machine.startRecording(now: origin, app: "Teams", event: recorded)
        XCTAssertEqual(machine.tick(observation(600, withMic: [], recorded)), [])
        XCTAssertEqual(machine.tick(observation(604, withMic: ["Teams"], recorded)), [])
        XCTAssertEqual(machine.phase, .recording)
    }

    func testWithoutReleasingMicDoesNotCutEvenIfCalendarChanges() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.startRecording(now: origin, app: "Teams", event: event("a", 0, 1800))
        XCTAssertEqual(machine.tick(observation(1900, withMic: ["Teams"], event("b", 1800, 3600))), [])
        XCTAssertEqual(machine.phase, .recording)
    }

    func testOverlappingEventDoesNotCut() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.startRecording(now: origin, app: "Teams", event: event("a", 0, 3600))
        let next = event("b", 1800, 3600)
        _ = machine.tick(observation(2700, withMic: [], next))
        XCTAssertEqual(machine.tick(observation(2702, withMic: ["Teams"], next)), [])
        XCTAssertEqual(machine.phase, .recording)
    }

    func testCallWithoutEventThatLinksToACalendarOneCuts() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.startRecording(now: origin, app: "Teams", event: nil)
        let next = event("b", 1800, 3600)
        _ = machine.tick(observation(1810, withMic: [], next))
        XCTAssertEqual(
            machine.tick(observation(1812, withMic: ["Teams"], next)),
            [.stop(reason: .meetingChanged), .ask(app: "Teams")])
    }

    func testJoiningTheNextOneEarlyCuts() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.startRecording(now: origin, app: "Teams", event: event("a", -60, 1740))
        let next = event("b", 1740, 3540)
        _ = machine.tick(observation(1680, withMic: [], next))
        XCTAssertEqual(
            machine.tick(observation(1682, withMic: ["Teams"], next)),
            [.stop(reason: .meetingChanged), .ask(app: "Teams")])
    }

    func testWithoutCalendarDoesNotCut() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.startRecording(now: origin, app: "Teams", event: event("a", 0, 1800))
        _ = machine.tick(observation(1900, withMic: [], nil))
        XCTAssertEqual(machine.tick(observation(1902, withMic: ["Teams"], nil)), [])
        XCTAssertEqual(machine.phase, .recording)
    }

    func testEventThatStartedBeforeRecordingDoesNotCut() {
        var machine = DetectionMachine(detectAfterSeconds: 5, endAfterSeconds: 20)
        machine.startRecording(now: origin, app: "Teams", event: nil)
        let next = event("b", -300, 3600)
        _ = machine.tick(observation(600, withMic: [], next))
        XCTAssertEqual(machine.tick(observation(602, withMic: ["Teams"], next)), [])
    }
}
