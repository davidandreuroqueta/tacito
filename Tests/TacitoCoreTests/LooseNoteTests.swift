import XCTest

@testable import TacitoCore

final class LooseNoteTests: XCTestCase {
    private let noteStart = Date(timeIntervalSince1970: 1_795_000_000)

    func testARecentLooseNoteWithTextJoinsTheRecording() {
        let soon = noteStart.addingTimeInterval(10 * 60)
        XCTAssertTrue(
            LooseNote.joinsRecording(loose: true, hasContent: true, noteStart: noteStart, recordingStart: soon))
        XCTAssertFalse(
            LooseNote.joinsRecording(loose: false, hasContent: true, noteStart: noteStart, recordingStart: soon))
        XCTAssertFalse(
            LooseNote.joinsRecording(loose: true, hasContent: false, noteStart: noteStart, recordingStart: soon))
    }

    func testAnOldLooseNoteStaysApart() {
        let late = noteStart.addingTimeInterval(LooseNote.joinWindow)
        XCTAssertFalse(
            LooseNote.joinsRecording(loose: true, hasContent: true, noteStart: noteStart, recordingStart: late))
    }

    func testClosingAnEmptyLooseNoteDeletesItAndAChangedOneIsAnnounced() {
        XCTAssertEqual(LooseNote.closing(loose: true, hasContent: false, changed: true), .deleteEmpty)
        XCTAssertEqual(LooseNote.closing(loose: false, hasContent: false, changed: true), .announceChange)
        XCTAssertEqual(LooseNote.closing(loose: true, hasContent: true, changed: false), .keep)
    }
}
