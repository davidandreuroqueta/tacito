import XCTest

@testable import TacitoCore

final class NotesTests: XCTestCase {
    func testEditedLineKeepsItsTimeAndNewOneTakesCurrent() {
        var marks = ParagraphMarks(text: "", at: 0)
        marks.update(text: "Dur", at: 10)
        marks.update(text: "Duración modificada", at: 14)
        XCTAssertEqual(marks.paragraphs.map(\.time), [10])
        marks.update(text: "Duración modificada\n", at: 30)
        marks.update(text: "Duración modificada\nMandar Excel", at: 65)
        XCTAssertEqual(marks.paragraphs.map(\.time), [10, 65])
        XCTAssertEqual(marks.paragraphs.map(\.text), ["Duración modificada", "Mandar Excel"])
        marks.update(text: "# Duración modificada\nMandar Excel", at: 200)
        XCTAssertEqual(marks.paragraphs.map(\.time), [10, 65])
        marks.update(text: "# Duración modificada\nRiesgo de tipo\nMandar Excel", at: 300)
        XCTAssertEqual(marks.paragraphs.map(\.time), [10, 300, 65])
        marks.update(text: "# Duración modificada\nMandar Excel", at: 310)
        XCTAssertEqual(marks.paragraphs.map(\.time), [10, 65])
    }

    func testSplitALine() {
        var marks = ParagraphMarks(text: "", at: 0)
        marks.update(text: "uno dos", at: 5)
        marks.update(text: "uno\ndos", at: 50)
        XCTAssertEqual(marks.paragraphs.map(\.time), [5, 50])
    }

    func testLoadFromJsonAndShift() {
        var marks = ParagraphMarks(text: "", at: 0)
        marks.update(text: "a", at: 100)
        marks.update(text: "a\n\nb", at: 200)
        let loaded = ParagraphMarks.load(text: "a\n\nb\nc", json: marks.json(), at: 999)
        XCTAssertEqual(loaded.paragraphs.map(\.time), [100, 200, 200])
        var shifted = loaded
        shifted.shift(150)
        XCTAssertEqual(shifted.paragraphs.map(\.time), [0, 50, 50])
        XCTAssertEqual(ParagraphMarks.load(text: "x", json: nil, at: 7).paragraphs.map(\.time), [7])
    }

    func testParagraphMarksRoundTripUsesNewKeys() throws {
        var marks = ParagraphMarks(text: "", at: 0)
        marks.update(text: "# Acme renewal", at: 1.04)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: marks.json()) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["version", "paragraphs"])
        let paragraphs = try XCTUnwrap(object["paragraphs"] as? [[String: Any]])
        XCTAssertEqual(paragraphs.count, 1)
        XCTAssertEqual(Set(paragraphs[0].keys), ["t", "text"])
        XCTAssertEqual(paragraphs[0]["text"] as? String, "# Acme renewal")
        let again = ParagraphMarks.load(text: "# Acme renewal", json: marks.json(), at: 99)
        XCTAssertEqual(again.paragraphs.map(\.time), [1.0])
    }

    func testParagraphMarksLoadLegacyJSON() {
        let legacy = Data(#"{"version": 1, "parrafos": [{"t": 3.5, "texto": "uno"}, {"t": 9.0, "texto": "dos"}]}"#.utf8)
        let marks = ParagraphMarks.load(text: "uno\ndos\ntres", json: legacy, at: 50)
        XCTAssertEqual(marks.paragraphs.map(\.time), [3.5, 9.0, 9.0])
    }

    func testNextScreenshot() {
        XCTAssertEqual(Notes.nextScreenshot(existing: [], folder: "capturas"), "capturas/001.png")
        XCTAssertEqual(
            Notes.nextScreenshot(existing: ["001.png", "007.png", "auto", ".DS_Store"], folder: "capturas"),
            "capturas/008.png")
    }

    func testCleanupNeverDeletesNotes() {
        XCTAssertEqual(Notes.cleanup(files: ["meta.json", "yo.wav", "otros.wav"], hasNotes: false), .deleteFolder)
        XCTAssertEqual(
            Notes.cleanup(files: ["meta.json", "yo.wav", "otros.wav", "notas.md"], hasNotes: false), .deleteFolder)
        XCTAssertEqual(
            Notes.cleanup(
                files: ["meta.json", "yo.wav", "otros.wav", "pantalla.mp4", "notas.md", "capturas"],
                hasNotes: true), .removeMedia(["yo.wav", "otros.wav", "pantalla.mp4"]))
    }

    func testTheUserIsToldWhatRemainsOfADiscardedRecording() {
        XCTAssertEqual(DiscardedRecording.deleted.explanation.text, "")
        XCTAssertFalse(DiscardedRecording.deleted.folderRemains)
        XCTAssertEqual(DiscardedRecording.keptNotes.explanation.english, " Your notes are kept.")
        XCTAssertNotEqual(
            DiscardedRecording.keptOtherFiles.explanation.text, DiscardedRecording.keptNotes.explanation.text)
        XCTAssertTrue(DiscardedRecording.keptOtherFiles.folderRemains)
    }

    func testEmptyTextIsNotANote() {
        XCTAssertFalse(Notes.hasContent(" \n\n "))
        XCTAssertTrue(Notes.hasContent("\n x"))
    }
}
