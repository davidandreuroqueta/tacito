import XCTest

@testable import TacitoCore

final class TaskLinkTests: XCTestCase {
    func testTaskLinkOnlyHTTPS() {
        XCTAssertNil(TaskLink(ref: "x", url: "javascript:alert(1)").link)
        XCTAssertNil(TaskLink(ref: "x", url: "http://linear.app/x").link)
        XCTAssertEqual(TaskLink(ref: "x", url: "https://linear.app/x").link?.absoluteString, "https://linear.app/x")
        XCTAssertNil(TaskLink(ref: "x", url: nil).link)
    }

    func testTaskReadsLegacyLinearAsLink() throws {
        let summary = try XCTUnwrap(After.read(Data(AfterTests.summary.utf8)))
        XCTAssertEqual(summary.tasks[1].links["linear"]?.ref, "ACME-12")
        XCTAssertEqual(summary.tasks[1].links["linear"]?.link?.absoluteString, "https://linear.app/x/issue/ACME-12")
        XCTAssertTrue(summary.tasks[0].links.isEmpty)
        XCTAssertEqual(summary.pendingIds(for: "linear"), [1])
        XCTAssertEqual(summary.pendingIds(for: "other"), [1, 2])
    }

    func testNewLinksWinAndAreWrittenWithoutLegacyKeys() throws {
        let json =
            #"{"id": 1, "text": "x", "linear": "OLD-1", "links": {"linear": {"ref": "ACME-9", "url": null}, "crm": {"ref": "T1", "url": null}}}"#
        let task = try JSONDecoder().decode(MeetingTask.self, from: Data(json.utf8))
        XCTAssertEqual(task.links["linear"]?.ref, "ACME-9")
        XCTAssertEqual(task.links["crm"]?.ref, "T1")
        let encoded = String(decoding: try JSONEncoder().encode(task), as: UTF8.self)
        XCTAssertFalse(encoded.contains("linear_url"))
        XCTAssertFalse(encoded.contains("\"linear\":\"OLD"))
        XCTAssertTrue(encoded.contains("\"links\""))
    }

}
