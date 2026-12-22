import TacitoCore
import XCTest

@testable import TacitoSystem

final class ArchiveTests: XCTestCase {
    private var base: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("archive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: base) }

    private let instant = Date(timeIntervalSince1970: 1_800_000_000)

    func testCreatesAPrivateFolderWithTheInitialMeta() throws {
        let folder = try Archive.create(base: base.path, title: "Budget review", app: "Teams", event: nil, now: instant)
        let meta = Archive.read(folder)
        XCTAssertEqual(meta["title"] as? String, "Budget review")
        XCTAssertEqual(meta["state"] as? String, "recording")
        XCTAssertEqual(Archive.start(folder), instant)
        let permissions = try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o700)
    }

    func testSameMinuteAndTitleGetADistinctFolder() throws {
        let first = try Archive.create(base: base.path, title: "Sync", app: nil, event: nil, now: instant)
        let second = try Archive.create(base: base.path, title: "Sync", app: nil, event: nil, now: instant)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(second.lastPathComponent.hasSuffix("-2"))
    }

    func testClosingRecordsTheResultAndWhetherThereAreNotes() throws {
        let folder = try Archive.create(base: base.path, title: "Sync", app: nil, event: nil, now: instant)
        try Data("- a note".utf8).write(to: folder.appendingPathComponent(MeetingFiles.notesMarkdown))
        let recording = MeetingMeta.Recording(
            duration: 61.4, microphoneDevices: ["Built-in Microphone [built-in]"], systemSources: [],
            incidents: [], insertedSilence: ["me": 0.04], screen: nil, hasNotes: false)
        try Archive.close(folder, recording: recording)
        let meta = Archive.read(folder)
        XCTAssertEqual(meta["state"] as? String, "recorded")
        XCTAssertEqual(meta["duration_s"] as? Int, 61)
        XCTAssertEqual(meta["notes"] as? Bool, true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("meta.json.tmp").path))
    }

    func testReassigningAMeetingRewritesItsMetaAndClearsTheBriefOfTheWrongEvent() throws {
        let wrong: [String: Any] = ["id": "check-in", "title": "Weekly check-in", "participants": ["Ana Ruiz"]]
        let folder = try Archive.create(
            base: base.path, title: "Weekly check-in", app: "Teams", event: wrong, now: instant)
        let brief = folder.appendingPathComponent("brief.json")
        try Data(#"{"ok": true, "brief_md": "**Last time**: check-in", "goals": ["Close access"]}"#.utf8).write(
            to: brief)
        let right: [String: Any] = ["id": "rollout", "title": "Rollout review", "participants": ["Mia Chen"]]
        try Archive.reassign(folder, title: "Rollout review", event: right)
        let meta = Archive.read(folder)
        XCTAssertEqual(meta["title"] as? String, "Rollout review")
        XCTAssertEqual(meta["participants"] as? [String], ["Mia Chen"])
        XCTAssertEqual((meta["event"] as? [String: Any])?["id"] as? String, "rollout")
        XCTAssertEqual(meta["state"] as? String, "recording")
        let cleared = try XCTUnwrap(Before.read(Data(contentsOf: brief)))
        XCTAssertEqual(cleared.briefMd, "")
        XCTAssertEqual(cleared.goals, [])
    }

    func testReassigningWithoutABriefDoesNotCreateOne() throws {
        let folder = try Archive.create(
            base: base.path, title: "Weekly check-in", app: "Teams", event: nil, now: instant)
        try Archive.reassign(folder, title: "Teams 17:00", event: nil)
        XCTAssertEqual(Archive.read(folder)["title"] as? String, "Teams 17:00")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("brief.json").path))
    }

    func testUnreadableMetaReadsAsEmpty() throws {
        let folder = base.appendingPathComponent("broken")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: folder.appendingPathComponent(MeetingFiles.meta))
        XCTAssertTrue(Archive.read(folder).isEmpty)
    }

    func testDamagedMetaIsNeverWrittenOver() throws {
        let folder = base.appendingPathComponent("broken")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let meta = folder.appendingPathComponent(MeetingFiles.meta)
        for damaged in ["{\"title\": \"Launch", "", "[]"] {
            try Data(damaged.utf8).write(to: meta)
            XCTAssertThrowsError(try Archive.update(folder) { $0 }) { error in
                XCTAssertTrue(error.localizedDescription.contains("meta.json"), error.localizedDescription)
            }
            XCTAssertThrowsError(try Archive.reassign(folder, title: "Rollout", event: nil))
            XCTAssertEqual(try String(contentsOf: meta, encoding: .utf8), damaged)
        }
    }

    func testAMissingMetaStartsEmpty() throws {
        let folder = base.appendingPathComponent("new")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Archive.update(folder) { meta in
            var meta = meta
            meta["title"] = "Launch"
            return meta
        }
        XCTAssertEqual(Archive.read(folder)["title"] as? String, "Launch")
    }

    func testWritingIntoAMissingFolderFails() {
        XCTAssertThrowsError(try Archive.write(["title": "x"], in: base.appendingPathComponent("missing")))
    }
}
