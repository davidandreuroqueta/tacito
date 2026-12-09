import XCTest

@testable import TacitoCore

final class RecordingFlowTests: XCTestCase {
    private let menu = RecordRequest(app: nil, source: "menu")
    private let teams = RecordRequest(app: "Teams", withScreen: true, source: "panel")

    func testRecordingBeginsOnlyWhenIdle() {
        var flow = RecordingFlow()
        XCTAssertEqual(flow.record(menu, recorderActive: false), .begin)
        XCTAssertTrue(flow.starting)
        XCTAssertEqual(flow.record(menu, recorderActive: false), .refuse)
        flow.startFinished()
        XCTAssertEqual(flow.record(menu, recorderActive: true), .refuse)
        XCTAssertTrue(flow.busy(recorderActive: true))
    }

    func testAStopWhileStartingWaitsForTheStartInsteadOfPolling() {
        var flow = RecordingFlow()
        _ = flow.record(menu, recorderActive: false)
        XCTAssertTrue(flow.stop(recorderActive: false))
        XCTAssertTrue(flow.stopping)
        flow.startFinished()
        XCTAssertTrue(flow.stopping)
        XCTAssertNil(flow.stopFinished())
        XCTAssertEqual(flow.phase, .idle)
    }

    func testAStopNeedsSomethingToStop() {
        var flow = RecordingFlow()
        XCTAssertFalse(flow.stop(recorderActive: false))
        XCTAssertTrue(flow.stop(recorderActive: true))
        XCTAssertFalse(flow.stop(recorderActive: true))
    }

    func testARecordDuringTheStopRunsWhenTheStopEnds() {
        var flow = RecordingFlow()
        _ = flow.stop(recorderActive: true)
        XCTAssertEqual(flow.record(teams, recorderActive: true), .afterStop)
        XCTAssertEqual(flow.stopFinished(), teams)
        XCTAssertNil(flow.pending)
        XCTAssertFalse(flow.busy(recorderActive: false))
    }

    func testQuittingDropsThePendingRecordAndRefusesNewOnes() {
        var flow = RecordingFlow()
        _ = flow.stop(recorderActive: true)
        _ = flow.record(teams, recorderActive: true)
        flow.terminate()
        XCTAssertNil(flow.pending)
        XCTAssertEqual(flow.record(menu, recorderActive: false), .refuse)
        XCTAssertNil(flow.stopFinished())
    }

    func testAWithdrawnQuestionForgetsThePendingRecord() {
        var flow = RecordingFlow()
        _ = flow.stop(recorderActive: true)
        _ = flow.record(teams, recorderActive: true)
        flow.withdrawPending()
        XCTAssertNil(flow.stopFinished())
    }
}
