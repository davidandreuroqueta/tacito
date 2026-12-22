import XCTest

@testable import TacitoCore

final class ScreenRulesTests: XCTestCase {
    func testAVideoWithFramesIsKeptEvenIfItsWriterFailed() {
        XCTAssertEqual(ScreenRules.ending(frames: 0, finished: false), .empty)
        XCTAssertEqual(ScreenRules.ending(frames: 0, finished: true), .empty)
        XCTAssertEqual(ScreenRules.ending(frames: 900, finished: true), .whole)
        XCTAssertEqual(ScreenRules.ending(frames: 900, finished: false), .cutShort)
    }

    func testChoosesTheScreenOfTheLargestWindow() {
        let screens = [CGRect(x: 0, y: 0, width: 1512, height: 982), CGRect(x: 1512, y: 0, width: 2560, height: 1440)]
        XCTAssertEqual(
            ScreenRules.choose(
                windows: [
                    CGRect(x: 1600, y: 100, width: 1200, height: 800),
                    CGRect(x: 10, y: 10, width: 200, height: 100),
                ], screens: screens), 1)
        XCTAssertEqual(ScreenRules.choose(windows: [], screens: screens), 0)
        XCTAssertNil(ScreenRules.choose(windows: [], screens: []))
    }

    func testSizeIsEvenAndBounded() {
        XCTAssertEqual(ScreenRules.size(width: 3024, height: 1964).width, 1920)
        XCTAssertEqual(ScreenRules.size(width: 3024, height: 1964).height % 2, 0)
        XCTAssertEqual(ScreenRules.size(width: 1280, height: 801).height, 800)
        let bitrate = ScreenRules.bitrate(width: 1920, height: 1080)
        XCTAssertTrue((250_000...900_000).contains(bitrate))
    }
}
