import XCTest

@testable import TacitoCore

final class PipelineCommandTests: XCTestCase {
    func testFailureReasonReadsTheErrorsList() {
        let failure = PipelineCommand.parse(
            TaskResponse.self, output: #"{"ok": false, "errors": [{"id": 1, "error": "task not found"}]}"#, code: 1)
        XCTAssertEqual(failure, .failure(CommandFailure("task not found")))
    }

    func testInvocationRunsTheModule() {
        XCTAssertEqual(PipelineCommand.invocation(["list"]), ["-I", "-m", "tacito", "list"])
    }
}
