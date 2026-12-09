import XCTest

@testable import TacitoCore

final class LiveCadenceTests: XCTestCase {
    let origin = Date(timeIntervalSince1970: 3_000_000)

    func testRecordingEverySixtySeconds() {
        var recordingCadence = BackgroundTranscription(interval: Live.recordingBackgroundInterval)
        XCTAssertEqual(recordingCadence.review(now: origin, recording: true, folder: "/a", enabled: true), .wait)
        XCTAssertEqual(recordingCadence.review(now: origin + 58, recording: true, folder: "/a", enabled: true), .wait)
        XCTAssertEqual(
            recordingCadence.review(now: origin + 60, recording: true, folder: "/a", enabled: true), .measureMemory)
        XCTAssertTrue(recordingCadence.decide(now: origin + 60, freeMemory: 25))
        XCTAssertEqual(recordingCadence.review(now: origin + 200, recording: true, folder: "/a", enabled: true), .wait)
        recordingCadence.finished(now: origin + 210)
        XCTAssertEqual(recordingCadence.review(now: origin + 268, recording: true, folder: "/a", enabled: true), .wait)
        XCTAssertEqual(
            recordingCadence.review(now: origin + 270, recording: true, folder: "/a", enabled: true), .measureMemory)
        XCTAssertFalse(recordingCadence.decide(now: origin + 270, freeMemory: 24))
    }

    func testPanelEveryThreeMinutes() {
        var panelCadence = BackgroundTranscription(interval: Live.panelInterval)
        _ = panelCadence.review(now: origin, recording: true, folder: "/a", enabled: true)
        XCTAssertEqual(panelCadence.review(now: origin + 179, recording: true, folder: "/a", enabled: true), .wait)
        XCTAssertEqual(panelCadence.review(now: origin + 180, recording: true, folder: "/a", enabled: false), .wait)
        XCTAssertEqual(
            panelCadence.review(now: origin + 180, recording: true, folder: "/a", enabled: true), .measureMemory)
    }
}
