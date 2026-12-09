import XCTest

@testable import TacitoCore

final class WindowRulesTests: XCTestCase {
    func testFirstTimeAlwaysOpensTheWindow() {
        XCTAssertTrue(WindowRules.showAtLaunch(firstTime: true, permissions: [.allowed], sessionLaunch: true))
    }

    func testMissingPermissionOpensTheWindowEvenAtLogin() {
        XCTAssertTrue(
            WindowRules.showAtLaunch(firstTime: false, permissions: [.allowed, .denied], sessionLaunch: true))
        XCTAssertTrue(WindowRules.showAtLaunch(firstTime: false, permissions: [.undecided], sessionLaunch: true))
    }

    func testLoginWithEverythingInOrderDoesNotBother() {
        XCTAssertFalse(
            WindowRules.showAtLaunch(firstTime: false, permissions: [.allowed, .disabled], sessionLaunch: true))
    }

    func testManualLaunchOpensTheWindow() {
        XCTAssertTrue(WindowRules.showAtLaunch(firstTime: false, permissions: [.allowed], sessionLaunch: false))
    }

    func testDisabledCalendarDoesNotCountAsMissing() {
        XCTAssertFalse(PermissionState.disabled.missing)
        XCTAssertFalse(PermissionState.allowed.missing)
    }

    func testIconHasNoTextExceptWhileRecording() {
        XCTAssertEqual(WindowRules.barText(recording: false, seconds: 125), "")
        XCTAssertEqual(WindowRules.barText(recording: true, seconds: 125), "2:05")
        XCTAssertEqual(WindowRules.barText(recording: true, seconds: 3725), "1:02:05")
        XCTAssertEqual(WindowRules.duration(-3), "0:00")
    }
}
