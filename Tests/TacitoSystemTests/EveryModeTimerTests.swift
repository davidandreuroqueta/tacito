import XCTest

@testable import TacitoSystem

@MainActor
final class EveryModeTimerTests: XCTestCase {
    func testItGoesOnWhileAMenuOrAnAlertKeepsTheRunLoopInItsOwnMode() {
        let alert = RunLoop.Mode("TacitoTestAlertMode")
        CFRunLoopAddCommonMode(CFRunLoopGetMain(), CFRunLoopMode(alert.rawValue as CFString))
        var ticks = 0
        let timer = Timer.repeatingInEveryMode(every: 0.02) { ticks += 1 }
        defer { timer.invalidate() }
        let limit = Date().addingTimeInterval(5)
        while ticks < 3, Date() < limit { RunLoop.main.run(mode: alert, before: Date().addingTimeInterval(0.1)) }
        XCTAssertGreaterThanOrEqual(ticks, 3)
    }
}
