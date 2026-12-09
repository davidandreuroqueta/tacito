import TacitoCore
import XCTest

@testable import TacitoSystem

final class ConfigStoreTests: XCTestCase {
    private var file: URL!

    override func setUpWithError() throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("config-\(UUID().uuidString).json")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: file) }

    private func store() -> ConfigStore {
        let path = file.path
        return ConfigStore { Config.load(path: path, legacyPath: path + ".missing", fallback: $0) }
    }

    private func write(_ json: String) throws { try Data(json.utf8).write(to: file) }

    func testABrokenFileKeepsTheLastValidConfig() throws {
        try write(#"{"python": "/venv/python", "max_hours": 2}"#)
        let store = store()
        try write(#"{"python": "/venv/python" "max_hours": 2}"#)
        store.reload()
        XCTAssertEqual(store.current.python, "/venv/python")
        XCTAssertEqual(store.current.maxHours, 2)
        XCTAssertEqual(store.problem, .invalidJSON(path: file.path))
    }

    func testAWrongValueKeepsItsLastValidValueAndTheRest() throws {
        try write(#"{"python": "/venv/python", "max_hours": 2}"#)
        let store = store()
        try write(#"{"python": "/other/python", "max_hours": "4"}"#)
        store.reload()
        XCTAssertEqual(store.current.python, "/other/python")
        XCTAssertEqual(store.current.maxHours, 2)
        XCTAssertEqual(store.problem, .invalidValues(path: file.path, keys: ["max_hours"]))
    }

    func testFixingTheFileClearsTheProblem() throws {
        try write("{")
        let store = store()
        XCTAssertNotNil(store.problem)
        try write(#"{"me": "Sam"}"#)
        store.reload()
        XCTAssertNil(store.problem)
        XCTAssertEqual(store.current.me, "Sam")
    }

    func testRemovingAKeyReturnsItToItsDefaultWithoutRelaunching() throws {
        try write(#"{"python": "/venv/python", "max_hours": 2}"#)
        let store = store()
        try write(#"{"python": "/venv/python"}"#)
        store.reload()
        XCTAssertEqual(store.current.maxHours, Config.default.maxHours)
        XCTAssertNil(store.problem)
    }
}
