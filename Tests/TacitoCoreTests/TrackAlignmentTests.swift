import XCTest

@testable import TacitoCore

final class TrackAlignmentTests: XCTestCase {
    func testFillsGaps() {
        var aligner = TrackAligner(origin: 100, sampleRate: 48000)
        XCTAssertEqual(aligner.adjustment(forBlockAt: 100), .none)
        aligner.record(48000)
        XCTAssertEqual(aligner.adjustment(forBlockAt: 101.003), .none)
        XCTAssertEqual(aligner.adjustment(forBlockAt: 101.02), .silence(8))
        XCTAssertEqual(aligner.adjustment(forBlockAt: 100.98), .discard(8))
        XCTAssertEqual(aligner.adjustment(forBlockAt: 103), .silence(96000))
        XCTAssertEqual(aligner.adjustment(forBlockAt: 100.5), .discard(24000))
    }
}
