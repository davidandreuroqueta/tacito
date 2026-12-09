import XCTest

@testable import TacitoCore

final class BackgroundTranscriptionTests: XCTestCase {
    let origin = Date(timeIntervalSince1970: 1_000_000)

    func testEveryThreeMinutesNeverTwoAtOnce() {
        var transcription = BackgroundTranscription()
        XCTAssertEqual(transcription.review(now: origin, recording: true, folder: "/a", enabled: true), .wait)
        XCTAssertEqual(transcription.review(now: origin + 170, recording: true, folder: "/a", enabled: true), .wait)
        XCTAssertEqual(
            transcription.review(now: origin + 180, recording: true, folder: "/a", enabled: true), .measureMemory)
        XCTAssertEqual(transcription.review(now: origin + 182, recording: true, folder: "/a", enabled: true), .wait)
        XCTAssertTrue(transcription.decide(now: origin + 181, freeMemory: 40))
        XCTAssertEqual(transcription.review(now: origin + 600, recording: true, folder: "/a", enabled: true), .wait)
        transcription.finished(now: origin + 650)
        XCTAssertEqual(transcription.review(now: origin + 700, recording: true, folder: "/a", enabled: true), .wait)
        XCTAssertEqual(
            transcription.review(now: origin + 830, recording: true, folder: "/a", enabled: true), .measureMemory)
    }

    func testLowMemorySkipsTheWholeRound() {
        var transcription = BackgroundTranscription()
        _ = transcription.review(now: origin, recording: true, folder: "/a", enabled: true)
        XCTAssertEqual(
            transcription.review(now: origin + 200, recording: true, folder: "/a", enabled: true), .measureMemory)
        XCTAssertFalse(transcription.decide(now: origin + 200, freeMemory: 24))
        XCTAssertFalse(transcription.inProgress)
        XCTAssertEqual(transcription.review(now: origin + 202, recording: true, folder: "/a", enabled: true), .wait)
        XCTAssertEqual(
            transcription.review(now: origin + 380, recording: true, folder: "/a", enabled: true), .measureMemory)
        XCTAssertFalse(transcription.decide(now: origin + 380, freeMemory: nil))
    }

    func testDisabledNotRecordingAndAnotherRecording() {
        var transcription = BackgroundTranscription()
        XCTAssertEqual(transcription.review(now: origin, recording: true, folder: "/a", enabled: false), .wait)
        XCTAssertEqual(transcription.review(now: origin + 999, recording: false, folder: "/a", enabled: true), .wait)
        _ = transcription.review(now: origin, recording: true, folder: "/a", enabled: true)
        XCTAssertEqual(transcription.review(now: origin + 500, recording: true, folder: "/b", enabled: true), .wait)
        XCTAssertEqual(transcription.review(now: origin + 600, recording: true, folder: "/b", enabled: true), .wait)
        XCTAssertEqual(
            transcription.review(now: origin + 680, recording: true, folder: "/b", enabled: true), .measureMemory)
    }
}
