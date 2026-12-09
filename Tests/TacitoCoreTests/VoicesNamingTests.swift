import XCTest

@testable import TacitoCore

final class VoicesNamingTests: XCTestCase {
    func testDuplicateVoiceIdsOnDiskKeepTheFirstName() {
        let voices = [
            Voice(id: "Speaker 1", track: "others", name: "Ana", seconds: 10, sample: [0, 3]),
            Voice(id: "Speaker 1", track: "others", name: "Luis", seconds: 5, sample: [4, 6]),
            Voice(id: "Speaker 2", track: "others", seconds: 5, sample: [7, 9]),
        ]
        XCTAssertEqual(Voices.typedNames(voices), ["Speaker 1": "Ana", "Speaker 2": ""])
    }

    func testNamingOutcomeReadsTheLastLine() {
        XCTAssertEqual(
            Voices.namingOutcome("progress\n{\"state\": \"transcribed\"}\n", code: 0).map { "ok" }, .success("ok"))
        XCTAssertEqual(
            Voices.namingOutcome(#"{"state": "error", "error": "index locked"}"#, code: 1).map { "ok" },
            .failure(CommandFailure("index locked")))
    }

    func testNamingWithoutAnAnswerIsAFailure() {
        guard case .failure = Voices.namingOutcome("Traceback", code: 1) else { return XCTFail("failure expected") }
    }
}
