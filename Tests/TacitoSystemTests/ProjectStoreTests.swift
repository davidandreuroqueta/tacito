import TacitoCore
import XCTest

@testable import TacitoSystem

final class ProjectStoreTests: XCTestCase {
    private var base: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("projects-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: base) }

    private func meeting(_ name: String, _ meta: [String: Any]) throws -> URL {
        let folder = base.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Archive.write(meta, in: folder)
        return folder
    }

    private func weekly(_ day: Int, project: String?, source: String = "you") -> [String: Any] {
        [
            "title": "Weekly sync", "participants": ["Alice Martin", "Bob Chen"],
            "start": "2030-01-0\(day)T10:00:00+01:00", "event": ["id": "S1"],
            "project": project ?? NSNull(), "project_source": source,
        ]
    }

    func testHistoryReadsDecidedMeetingsOnly() throws {
        _ = try meeting("a", weekly(1, project: "Acme"))
        _ = try meeting("b", ["title": "Undecided"])
        let skipped = try meeting("c", weekly(2, project: "Acme"))
        try Data("x".utf8).write(to: base.appendingPathComponent("index.sqlite"))
        XCTAssertEqual(ProjectStore.history(base: base).count, 2)
        XCTAssertEqual(ProjectStore.history(base: base, excluding: skipped).map(\.start), ["2030-01-01T10:00:00+01:00"])
    }

    func testAddKeepsTheListAndNamesMergeHistory() throws {
        XCTAssertEqual(ProjectStore.known(base: base), [])
        XCTAssertEqual(try ProjectStore.add("Initech", base: base), "Initech")
        XCTAssertEqual(try ProjectStore.add("initech", base: base), "Initech")
        XCTAssertThrowsError(try ProjectStore.add("   ", base: base))
        _ = try meeting("a", weekly(1, project: "Acme"))
        XCTAssertEqual(ProjectStore.known(base: base), ["Initech"])
        XCTAssertEqual(ProjectStore.names(base: base), ["Acme", "Initech"])
        XCTAssertEqual(try ProjectStore.add(" acme", base: base), "Acme")
        XCTAssertEqual(ProjectStore.known(base: base), ["Initech", "Acme"])
    }

    func testGuessLearnsFromTheSeriesAndAssignWritesMeta() throws {
        for day in 1...3 { _ = try meeting("m\(day)", weekly(day, project: "Acme")) }
        var fresh = weekly(4, project: nil)
        fresh.removeValue(forKey: "project")
        fresh.removeValue(forKey: "project_source")
        let folder = try meeting("m4", fresh)
        let guess = ProjectStore.guess(folder: folder, base: base, me: [])
        XCTAssertEqual(guess.level, .auto)
        XCTAssertEqual(guess.project, "Acme")
        try ProjectStore.assign(try XCTUnwrap(guess.decision), to: folder)
        let meta = Archive.read(folder)
        XCTAssertEqual(meta["project"] as? String, "Acme")
        XCTAssertEqual(meta["project_source"] as? String, "auto")
        XCTAssertEqual(meta["title"] as? String, "Weekly sync")
    }
}
