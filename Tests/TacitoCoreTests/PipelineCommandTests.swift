import XCTest

@testable import TacitoCore

final class PipelineCommandTests: XCTestCase {
    func testFailureReasonReadsTheErrorsList() {
        let failure = PipelineCommand.parse(
            TaskResponse.self, output: #"{"ok": false, "errors": [{"id": 1, "error": "task not found"}]}"#, code: 1)
        XCTAssertEqual(failure, .failure(CommandFailure("task not found")))
    }

    func testATranslatedReasonIsShownAndItsEnglishIsLogged() {
        let failure = PipelineCommand.reason(["error": "el término está vacío", "error_en": "the term is empty"])
        XCTAssertEqual(failure.text, "el término está vacío")
        XCTAssertEqual(failure.english, "the term is empty")
        XCTAssertEqual(PipelineCommand.reason(["error": "raw"]).english, "raw")
    }

    func testInvocationRunsTheModule() {
        XCTAssertEqual(PipelineCommand.invocation(["list"]), ["-I", "-m", "tacito", "list"])
    }
}
