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

    func testUnreadableMetaReadsAsEmpty() throws {
        let folder = base.appendingPathComponent("broken")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: folder.appendingPathComponent(MeetingFiles.meta))
        XCTAssertTrue(Archive.read(folder).isEmpty)
    }

    func testWritingIntoAMissingFolderFails() {
        XCTAssertThrowsError(try Archive.write(["title": "x"], in: base.appendingPathComponent("missing")))
    }
}
