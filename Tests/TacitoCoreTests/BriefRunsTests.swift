import XCTest

@testable import TacitoCore

final class BriefRunsTests: XCTestCase {
    private let folder = "/meetings/2026-12-15_1700_Weekly"

    func testABriefOfTheCurrentEventIsKept() {
        var runs = BriefRuns()
        let run = runs.launch(folder)
        XCTAssertTrue(runs.isRunning(folder))
        XCTAssertEqual(runs.finish(folder, run: run, succeeded: true), .init(current: true, clearFile: false))
        XCTAssertFalse(runs.isRunning(folder))
    }

    func testTheBriefOfAnAbandonedEventIsClearedWhenNoOtherBriefFollows() {
        var runs = BriefRuns()
        let old = runs.launch(folder)
        runs.supersede(folder)
        XCTAssertEqual(runs.finish(folder, run: old, succeeded: true), .init(current: false, clearFile: true))
    }

    func testAFailedOldBriefWroteNothingSoNothingIsCleared() {
        var runs = BriefRuns()
        let old = runs.launch(folder)
        runs.supersede(folder)
        XCTAssertEqual(runs.finish(folder, run: old, succeeded: false), .init(current: false, clearFile: false))
    }

    func testTheNewEventBriefOverwritesTheOldOne() {
        var runs = BriefRuns()
        let old = runs.launch(folder)
        let new = runs.launch(folder)
        XCTAssertEqual(runs.finish(folder, run: old, succeeded: true), .init(current: false, clearFile: false))
        XCTAssertTrue(runs.isRunning(folder))
        XCTAssertEqual(runs.finish(folder, run: new, succeeded: true), .init(current: true, clearFile: false))
    }

    func testWhenTheNewEventBriefFailsTheOldOneIsCleared() {
        var runs = BriefRuns()
        let old = runs.launch(folder)
        let new = runs.launch(folder)
        _ = runs.finish(folder, run: old, succeeded: true)
        XCTAssertEqual(runs.finish(folder, run: new, succeeded: false), .init(current: true, clearFile: true))
    }

    func testFoldersAreIndependent() {
        var runs = BriefRuns()
        let first = runs.launch(folder)
        let other = runs.launch("/meetings/other")
        runs.supersede("/meetings/other")
        XCTAssertEqual(runs.finish(folder, run: first, succeeded: true), .init(current: true, clearFile: false))
        XCTAssertEqual(
            runs.finish("/meetings/other", run: other, succeeded: true), .init(current: false, clearFile: true))
    }
}
