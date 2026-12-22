import TacitoCore
import XCTest

@testable import TacitoSystem

final class NotesStoreTests: XCTestCase {
    private var base: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("notes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: base) }

    private func folder(_ name: String) throws -> URL {
        let url = base.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testSavesMarkdownAndParagraphInstants() throws {
        let meeting = try folder("meeting")
        let store = NotesStore(folder: meeting, start: Date().addingTimeInterval(-30))
        store.textChanged("First point")
        store.saveNow()
        let markdown = try String(contentsOf: meeting.appendingPathComponent(Notes.markdownFile), encoding: .utf8)
        XCTAssertEqual(markdown, "First point")
        let json = try Data(contentsOf: meeting.appendingPathComponent(Notes.jsonFile))
        XCTAssertEqual(ParagraphMarks.load(text: markdown, json: json, at: 0).paragraphs.first?.text, "First point")
    }

    func testWhileRecordingTheInstantsComeFromTheAudioAndNotFromTheTimeOfDay() throws {
        let store = NotesStore(folder: try folder("meeting"), start: Date().addingTimeInterval(-900))
        store.recordedSeconds = { 300 }
        store.textChanged("After ten minutes with the lid closed")
        XCTAssertEqual(store.marks.times, [300])
        store.recordedSeconds = { nil }
        store.textChanged("After ten minutes with the lid closed\nOnce it ended")
        XCTAssertEqual(try XCTUnwrap(store.marks.times.last), 900, accuracy: 5)
    }

    func testUnreadableNotesAreNeverOverwritten() throws {
        let meeting = try folder("meeting")
        let original = Data([0xFF, 0xFE, 0x00])
        try original.write(to: meeting.appendingPathComponent(Notes.markdownFile))
        let store = NotesStore(folder: meeting, start: Date())
        XCTAssertTrue(store.readOnly)
        XCTAssertNotNil(store.problem)
        XCTAssertTrue(store.hasContent)
        store.textChanged("replacement")
        store.saveNow()
        XCTAssertEqual(try Data(contentsOf: meeting.appendingPathComponent(Notes.markdownFile)), original)
    }

    func testNotesThatCannotBeSavedAreReportedAndTriedAgain() throws {
        let meeting = try folder("meeting")
        let files = FileManager.default
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: meeting.path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: meeting.path) }
        let store = NotesStore(folder: meeting, start: Date(), retryAfter: 0.2)
        XCTAssertNil(store.problem)
        var reported: [String?] = []
        let saved = expectation(description: "saved in the end")
        store.onProblem = { problem in
            reported.append(problem?.english)
            if problem == nil { saved.fulfill() }
        }
        store.textChanged("Budget approved")
        store.saveNow()
        store.saveNow()
        XCTAssertEqual(reported.count, 1)
        XCTAssertTrue(try XCTUnwrap(reported[0]).hasPrefix("Your notes are not being saved"))
        store.markWarned()
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: meeting.path)
        wait(for: [saved], timeout: 5)
        XCTAssertNil(store.problem)
        let markdown = try String(contentsOf: meeting.appendingPathComponent(Notes.markdownFile), encoding: .utf8)
        XCTAssertEqual(markdown, "Budget approved")
    }

    func testScreenshotsAreNumbered() throws {
        let store = NotesStore(folder: try folder("meeting"), start: Date())
        let first = try XCTUnwrap(store.saveScreenshot(png: Data([1])))
        let second = try XCTUnwrap(store.saveScreenshot(png: Data([2])))
        XCTAssertNotEqual(first, second)
    }

    func testMovingKeepsTheNotesTheRecordingAlreadyHas() throws {
        let loose = try folder("loose")
        let recording = try folder("recording")
        try Data("kept".utf8).write(to: recording.appendingPathComponent(Notes.markdownFile))
        let store = NotesStore(folder: loose, start: Date())
        store.textChanged("loose text")
        let moved = try XCTUnwrap(store.moveTo(recording, start: Date()))
        XCTAssertEqual(moved.text, "kept")
    }

    func testMovingCarriesTheNoteOver() throws {
        let loose = try folder("loose")
        let recording = try folder("recording")
        let start = Date()
        let store = NotesStore(folder: loose, start: start)
        store.textChanged("loose text")
        let moved = try XCTUnwrap(store.moveTo(recording, start: start.addingTimeInterval(10)))
        XCTAssertEqual(moved.text, "loose text")
        XCTAssertFalse(FileManager.default.fileExists(atPath: loose.appendingPathComponent(Notes.markdownFile).path))
    }
}
