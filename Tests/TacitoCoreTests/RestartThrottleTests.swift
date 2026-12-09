import XCTest

@testable import TacitoCore

final class RestartThrottleTests: XCTestCase {
    func testTooManyRestartsInAMinuteWaitTheLongPause() {
        var throttle = RestartThrottle(limit: 3, pause: 20)
        for second in [0.0, 10, 20] { throttle.restarted(at: second) }
        XCTAssertEqual(throttle.recent(now: 30), 3)
        XCTAssertEqual(throttle.wait(for: 0.3, now: 30), 20)
        XCTAssertEqual(throttle.wait(for: 30, now: 30), 30)
    }

    func testOldRestartsNoLongerCount() {
        var throttle = RestartThrottle(limit: 3, pause: 20)
        for second in [0.0, 10, 20] { throttle.restarted(at: second) }
        XCTAssertEqual(throttle.wait(for: 0.3, now: 65), 0.3)
        XCTAssertEqual(throttle.recent(now: 65), 2)
    }

    func testRetryDelaysDoubleUpToTheirCap() {
        XCTAssertEqual((1...6).map { retryDelay($0, cap: 8) }, [0.5, 1, 2, 4, 8, 8])
    }
}
