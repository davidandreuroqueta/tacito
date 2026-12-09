import XCTest

@testable import TacitoCore

final class RecordingSummaryTests: XCTestCase {
    func testIncidentsCarryTheElapsedTime() {
        XCTAssertEqual(RecordingSummary.incident("mic lost", elapsed: 3725.9), "01:02:05 mic lost")
        XCTAssertEqual(RecordingSummary.incident("start", elapsed: -1), "00:00:00 start")
    }

    func testTheDurationIsTheLongestOfTracksAndClock() {
        XCTAssertEqual(RecordingSummary.duration(tracks: [61, 59.5], wallClock: 60), 61)
        XCTAssertEqual(RecordingSummary.duration(tracks: [], wallClock: 12), 12)
    }

    func testThePlanBSourceIsListedAfterTheTap() {
        XCTAssertEqual(
            RecordingSummary.meetingAudio(tap: ["tap A"], screenCaptureKit: true), ["tap A", "ScreenCaptureKit"])
        XCTAssertEqual(RecordingSummary.meetingAudio(tap: [], screenCaptureKit: false), [])
    }
}
