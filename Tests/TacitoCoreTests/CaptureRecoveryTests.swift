import XCTest

@testable import TacitoCore

final class CaptureRecoveryTests: XCTestCase {
    private var recovery = CaptureRecovery(
        silence: 3, longestRetry: 8, throttle: RestartThrottle(limit: 4, pause: 15))

    private func reattach(at now: Double) throws {
        let attempt = try XCTUnwrap(recovery.schedule(now: now))
        XCTAssertTrue(recovery.begins(attempt, now: now + attempt.wait))
        recovery.started(now: now + attempt.wait)
    }

    func testAudioAfterTheStartIsReportedOnce() {
        recovery.started(now: 10)
        XCTAssertEqual(recovery.health(lastBlock: 9, now: 11), .steady)
        XCTAssertEqual(recovery.health(lastBlock: 11.9, now: 12), .hearing(missingFor: nil))
        XCTAssertEqual(recovery.health(lastBlock: 12.9, now: 13), .steady)
    }

    func testStartingWithoutAudioCountsAsAFailedAttempt() throws {
        recovery.started(now: 0)
        XCTAssertEqual(recovery.health(lastBlock: 0, now: 4), .stalled)
        XCTAssertEqual(recovery.retries, 1)
        try reattach(at: 4)
        XCTAssertEqual(recovery.retries, 1)
        XCTAssertEqual(recovery.health(lastBlock: 0, now: 8), .stalled)
        XCTAssertEqual(recovery.retries, 2)
    }

    func testOnlyAudioClearsTheFailedAttempts() throws {
        XCTAssertEqual(recovery.failed(), 0.5)
        XCTAssertEqual(recovery.failed(), 1)
        try reattach(at: 1)
        XCTAssertEqual(recovery.retries, 2)
        XCTAssertEqual(recovery.health(lastBlock: 1.9, now: 2), .hearing(missingFor: nil))
        XCTAssertEqual(recovery.retries, 0)
    }

    func testACutAfterHearingAudioIsNotAFailedAttempt() {
        recovery.started(now: 0)
        XCTAssertEqual(recovery.health(lastBlock: 0.9, now: 1), .hearing(missingFor: nil))
        XCTAssertEqual(recovery.health(lastBlock: 0.9, now: 5), .stalled)
        XCTAssertEqual(recovery.retries, 0)
    }

    func testNothingStallsWhileAnAttemptIsPending() throws {
        recovery.started(now: 0)
        XCTAssertEqual(recovery.health(lastBlock: 0, now: 4), .stalled)
        let attempt = try XCTUnwrap(recovery.schedule(now: 4))
        XCTAssertTrue(recovery.isPending)
        XCTAssertEqual(recovery.health(lastBlock: 0, now: 9), .steady)
        XCTAssertTrue(recovery.begins(attempt, now: 9))
        XCTAssertTrue(recovery.isPending)
        recovery.started(now: 10)
        XCTAssertFalse(recovery.isPending)
    }

    func testMissingAudioIsReportedOnceUntilItComesBack() throws {
        recovery.started(now: 0)
        XCTAssertEqual(recovery.health(lastBlock: 0.9, now: 1), .hearing(missingFor: nil))
        _ = recovery.schedule(now: 2)
        XCTAssertEqual(recovery.health(lastBlock: 1, now: 16), .steady)
        XCTAssertEqual(recovery.health(lastBlock: 1, now: 17), .missing(for: 16))
        XCTAssertEqual(recovery.health(lastBlock: 1, now: 18), .steady)
        recovery.started(now: 20)
        XCTAssertEqual(recovery.health(lastBlock: 21, now: 21), .hearing(missingFor: 20))
        XCTAssertEqual(recovery.health(lastBlock: 21, now: 37), .missing(for: 16))
    }

    func testOnlyTheLastAttemptBegins() throws {
        let first = try XCTUnwrap(recovery.schedule(now: 0))
        let second = try XCTUnwrap(recovery.schedule(after: 2, now: 0))
        XCTAssertEqual(second.wait, 2)
        XCTAssertFalse(recovery.begins(first, now: 1))
        XCTAssertTrue(recovery.isCurrent(second))
        XCTAssertTrue(recovery.begins(second, now: 2))
    }

    func testTooManyRestartsInAMinuteWaitLonger() throws {
        for second in [0.0, 5, 10, 15] { try reattach(at: second) }
        XCTAssertEqual(recovery.schedule(now: 20)?.wait, 15)
        XCTAssertEqual(recovery.schedule(now: 90)?.wait, 0.3)
    }

    func testRetriesWaitLongerUpToTheirLimit() {
        XCTAssertEqual((1...6).map { _ in recovery.failed() }, [0.5, 1, 2, 4, 8, 8])
    }

    func testNothingIsScheduledOrBegunAfterTheEnd() throws {
        let attempt = try XCTUnwrap(recovery.schedule(now: 0))
        recovery.end()
        XCTAssertTrue(recovery.isOver)
        XCTAssertFalse(recovery.begins(attempt, now: 1))
        XCTAssertFalse(recovery.isCurrent(attempt))
        XCTAssertNil(recovery.schedule(now: 2))
        XCTAssertEqual(recovery.health(lastBlock: 0, now: 60), .steady)
    }
}
