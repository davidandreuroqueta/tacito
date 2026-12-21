import XCTest

@testable import TacitoCore

final class MeetingProjectTests: XCTestCase {
    func testDecisionNeedsASourceExceptForOlderProjects() {
        XCTAssertNil(MeetingProject.decision([:]))
        XCTAssertNil(MeetingProject.decision(["project": "  "]))
        XCTAssertEqual(
            MeetingProject.decision(["project": "Acme"]), ProjectDecision(project: "Acme", source: .imported))
        XCTAssertEqual(
            MeetingProject.decision(["project": NSNull(), "project_source": "you"]),
            ProjectDecision(project: nil, source: .you))
        XCTAssertNil(MeetingProject.decision(["project_source": "guess"]))
    }

    func testAssignedWritesBothKeysAndKeepsTheRest() {
        let meta = MeetingProject.assigned(
            ["title": "Sync"], ProjectDecision(project: " Acme   Labs ", source: .suggested))
        XCTAssertEqual(meta["title"] as? String, "Sync")
        XCTAssertEqual(meta["project"] as? String, "Acme Labs")
        XCTAssertEqual(meta["project_source"] as? String, "suggested")
        let none = MeetingProject.assigned(meta, ProjectDecision(project: nil, source: .you))
        XCTAssertTrue(none["project"] is NSNull)
        XCTAssertEqual(MeetingProject.decision(none), ProjectDecision(project: nil, source: .you))
    }

    func testSampleReadsTitlePeopleAndSeries() {
        let meta: [String: Any] = [
            "title": "Sync", "participants": ["Alice"], "start": "2030-01-02T10:00:00+01:00",
            "event": ["id": "S1"], "project": "Acme", "project_source": "auto",
        ]
        XCTAssertEqual(
            MeetingProject.sample(meta),
            ProjectSample(
                title: "Sync", participants: ["Alice"], series: "S1", project: "Acme", source: .auto,
                start: "2030-01-02T10:00:00+01:00"))
        XCTAssertNil(MeetingProject.sample(["title": "Sync"]))
        XCTAssertEqual(ProjectSource.you.weight, 1)
        XCTAssertEqual(ProjectSource.auto.weight, 0.5)
    }

    func testListReadsAddsAndDeduplicates() throws {
        XCTAssertEqual(ProjectList.read(nil), [])
        XCTAssertEqual(ProjectList.read(Data("[]".utf8)), [])
        let first = try XCTUnwrap(ProjectList.adding("Acme", to: nil))
        XCTAssertEqual(first.name, "Acme")
        XCTAssertEqual(ProjectList.read(first.data), ["Acme"])
        let again = try XCTUnwrap(ProjectList.adding(" acme ", to: first.data))
        XCTAssertEqual(again.name, "Acme")
        XCTAssertEqual(ProjectList.read(again.data), ["Acme"])
        let second = try XCTUnwrap(ProjectList.adding("Globex", to: again.data))
        XCTAssertEqual(ProjectList.read(second.data), ["Acme", "Globex"])
        XCTAssertNil(ProjectList.adding("  ", to: second.data))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: second.data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 1)
    }

    func testMergedKeepsFirstSpelling() {
        XCTAssertEqual(
            ProjectList.merged(["acme", "Globex"], ["ACME", "", "Initech"]), ["acme", "Globex", "Initech"])
    }

    func testContractSampleListReads() throws {
        let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ContractSamples/projects.json")
        XCTAssertEqual(ProjectList.read(try Data(contentsOf: sample)), ["Acme", "Northwind"])
    }

    func testContractSampleMetaReads() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ContractSamples/meta.project.json")
        let meta = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual(MeetingProject.decision(meta), ProjectDecision(project: "Acme", source: .you))
        XCTAssertEqual(MeetingProject.sample(meta)?.series, "8F2C1D4E-0001")
    }
}
