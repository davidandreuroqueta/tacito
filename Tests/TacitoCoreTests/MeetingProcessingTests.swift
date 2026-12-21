import XCTest

@testable import TacitoCore

final class MeetingProcessingTests: XCTestCase {
    func testTheSampleOfAFailedSummarySaysWhy() throws {
        let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ContractSamples/meta.summary-failed.json")
        let meta = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: sample)) as? [String: Any])
        let processing = MeetingProcessing(meta: meta)
        XCTAssertEqual(processing.state, .transcribed)
        XCTAssertEqual(processing.problem, .summary("The model failed: 500"))
        XCTAssertTrue(processing.canStartAgain)
    }

    func testAFailedTranscriptionIsNotAFailedSummary() {
        let meta: [String: Any] = ["state": "error", "error": "no audio", "summary_error": "an older one"]
        XCTAssertEqual(MeetingProcessing(meta: meta).problem, .transcription("no audio"))
    }

    func testOnlyAMeetingWithSomethingToProcessCanStartAgain() {
        let able = MeetingMeta.State.allCases.filter {
            MeetingProcessing(meta: ["state": $0.rawValue]).canStartAgain
        }
        XCTAssertEqual(able, [.recorded, .transcribed, .summarized, .error])
        XCTAssertFalse(MeetingProcessing(meta: [:]).canStartAgain)
        XCTAssertNil(MeetingProcessing(meta: ["state": "summarized"]).problem)
    }
}
