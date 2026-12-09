import XCTest

@testable import TacitoCore

final class LiveContractPythonTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    func testRealPythonOutput() {
        let line =
            #"{"ok": true, "mode": "minute", "question": null, "answer": "- Falta la aprobación de seguridad.\n- Mañana a las 8:30.", "at_s": 180.0, "time": "22:07", "covered_until": 180.0, "seconds": 4.8}"#
        guard case .success(let answer) = PipelineCommand.parse(LiveAnswer.self, output: line + "\n", code: 0) else {
            return XCTFail()
        }
        XCTAssertEqual(answer.mode, "minute")
        XCTAssertEqual(answer.coveredUntil, 180)
        XCTAssertEqual(answer.meta, "22:07 · hasta 3:00 · en 5 s")
        XCTAssertEqual(Live.readAnswers(Data((line + "\n" + line + "\n").utf8)).count, 2)
        XCTAssertEqual(
            PipelineCommand.parse(LiveAnswer.self, output: #"{"ok": false, "error": "cancelled"}"# + "\n", code: 143),
            .failure(CommandFailure("cancelled")))
    }
}
