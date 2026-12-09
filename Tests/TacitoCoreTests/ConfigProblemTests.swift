import XCTest

@testable import TacitoCore

final class ConfigProblemTests: XCTestCase {
    func testEmptyPythonIsReportedByHealth() {
        L10n.language = "en"
        defer { L10n.language = nil }
        var config = Config.default
        XCTAssertEqual(
            config.pipelineProblem(isExecutable: { _ in true })?.text,
            "The pipeline environment is missing: run scripts/build-app.sh")
        config.python = "  "
        XCTAssertNotNil(config.pipelineProblem(isExecutable: { _ in true }))
        config.python = "/opt/missing/python"
        XCTAssertEqual(
            config.pipelineProblem(isExecutable: { _ in false })?.text,
            "The pipeline Python cannot run (/opt/missing/python): run scripts/build-app.sh")
        var asked: [String] = []
        config.python = "~/venv/bin/python"
        XCTAssertNil(
            config.pipelineProblem(isExecutable: {
                asked.append($0)
                return true
            }))
        XCTAssertEqual(asked, [NSString(string: "~/venv/bin/python").expandingTildeInPath])
    }

    func testProblemsAreLocalized() {
        L10n.language = "es"
        defer { L10n.language = nil }
        XCTAssertEqual(
            ConfigProblem.invalidJSON(path: "/c.json").message,
            "/c.json no es un JSON válido; uso los últimos ajustes válidos")
        XCTAssertEqual(
            Config.default.pipelineProblem(isExecutable: { _ in true })?.text,
            "Falta el entorno del pipeline: ejecuta scripts/build-app.sh")
    }
}
