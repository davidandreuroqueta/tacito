import XCTest

@testable import TacitoSystem

final class BackgroundSlotTests: XCTestCase {
    private final class FakeJob: CancellableJob {
        var cancelled = false
        func cancel() { cancelled = true }
    }

    func testTheFirstJobFinishingDoesNotForgetTheSecond() {
        let slot = BackgroundSlot<FakeJob>()
        let first = FakeJob()
        let second = FakeJob()
        XCTAssertTrue(slot.register(first, ticket: slot.ticket))
        XCTAssertTrue(slot.register(second, ticket: slot.ticket))
        slot.finished(first)
        XCTAssertTrue(slot.running === second)
        slot.cancelAll()
        XCTAssertTrue(second.cancelled)
        XCTAssertFalse(first.cancelled)
    }

    func testAJobLaunchedBeforeACancelIsRefused() {
        let slot = BackgroundSlot<FakeJob>()
        let ticket = slot.ticket
        slot.cancelAll()
        XCTAssertFalse(slot.register(FakeJob(), ticket: ticket))
        XCTAssertNil(slot.running)
        XCTAssertTrue(slot.register(FakeJob(), ticket: slot.ticket))
    }

    func testFinishingTheCurrentJobEmptiesTheSlot() {
        let slot = BackgroundSlot<FakeJob>()
        let job = FakeJob()
        _ = slot.register(job, ticket: slot.ticket)
        slot.finished(job)
        XCTAssertNil(slot.running)
        slot.cancelAll()
        XCTAssertFalse(job.cancelled)
    }
}
