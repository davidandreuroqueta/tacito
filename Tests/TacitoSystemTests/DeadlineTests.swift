import XCTest

@testable import TacitoSystem

final class DeadlineTests: XCTestCase {
    func testWorkThatNeverFinishesStillAnswersAtTheDeadline() async {
        let started = Date()
        let outcome = await Deadline.race(seconds: 0.2) {
            await withCheckedContinuation { (_: CheckedContinuation<Void, Never>) in }
        }
        XCTAssertEqual(outcome, .timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testWorkThatFinishesInTimeIsReportedAsFinished() async {
        let outcome = await Deadline.race(seconds: 5) {}
        XCTAssertEqual(outcome, .finished)
    }

    func testTheQuitLogSaysWhetherTheRecordingClosed() {
        XCTAssertTrue(Deadline.quitLine(.finished).hasPrefix("quit: recording closed"))
        XCTAssertTrue(Deadline.quitLine(.timedOut).contains("did not close in 15 s"))
    }
}
