import TacitoCore
import XCTest

@testable import TacitoSystem

final class PipelineInvocationTests: XCTestCase {
    func testMissingPythonIsReportedAsAFailureNotAnEmptyAnswer() {
        let invocation = PipelineInvocation(python: "/nonexistent/python")
        let result: Result<[String], CommandFailure> = invocation.command(
            "search", invocation.request(["search", "--json", "x"], timeout: 5)
        ) { _ in .success([]) }
        guard case .failure(let failure) = result else { return XCTFail("failure expected") }
        XCTAssertTrue(failure.message.contains("pipeline"))
    }

    func testTimeoutIsDescribedWithItsBudget() {
        XCTAssertEqual(
            PipelineInvocation.describe(.timedOut(seconds: 60)).message, L10n.text("did not answer in %lld s", 60))
    }

    func testRequestsRunTheIsolatedModule() {
        let request = PipelineInvocation(python: "/venv/python").request(["list"], timeout: 1)
        XCTAssertEqual(request.arguments, ["-I", "-m", "tacito", "list"])
        XCTAssertEqual(request.environment?["PYTHONUNBUFFERED"], "1")
    }
}

final class PipelineInvocationLogTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    func testThePipelineIsToldTheLanguageOfTheInterface() {
        XCTAssertEqual(PipelineInvocation.environment["TACITO_UI_LANGUAGE"], "es")
        L10n.language = nil
        XCTAssertTrue(["en", "es"].contains(PipelineInvocation.environment["TACITO_UI_LANGUAGE"] ?? ""))
    }

    func testProcessFailuresLogInEnglishEvenInSpanish() {
        XCTAssertEqual(PipelineInvocation.describe(.timedOut(seconds: 5)).english, "did not answer in 5 s")
        XCTAssertEqual(PipelineInvocation.describe(.cancelled).english, "cancelled")
        let start = PipelineInvocation.describe(
            .cannotStart(Phrase(text: "El archivo no existe.", english: "NSCocoaErrorDomain 4")))
        XCTAssertEqual(start.english, "the pipeline does not start: NSCocoaErrorDomain 4")
        XCTAssertTrue(start.message.contains("El archivo no existe."))
    }
}
