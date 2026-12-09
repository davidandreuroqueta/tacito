import XCTest

@testable import TacitoCore

final class NotesEditingTests: XCTestCase {
    func testInsertAboveAndEditBelowInOneChange() {
        var marks = ParagraphMarks(text: "", at: 0)
        marks.update(text: "a\nb", at: 1)
        marks.update(text: "x\na\nbb", at: 5)
        XCTAssertEqual(marks.paragraphs.map(\.time), [5, 1, 1])
        var otherMarks = ParagraphMarks(text: "", at: 0)
        otherMarks.update(text: "uno\ndos\ntres", at: 2)
        otherMarks.update(text: "cero\nuno\ndos!\ntres", at: 9)
        XCTAssertEqual(otherMarks.paragraphs.map(\.time), [9, 2, 2, 2])
    }

    func testClearingALineAndWritingSomethingElseIsANewNote() {
        var marks = ParagraphMarks(text: "", at: 0)
        marks.update(text: "vieja", at: 3)
        marks.update(text: "", at: 50)
        marks.update(text: "nueva", at: 60)
        XCTAssertEqual(marks.paragraphs.map(\.time), [60])
    }

    func testRandomEditsStayConsistent() {
        var generator = SystemRandomNumberGenerator()
        var marks = ParagraphMarks(text: "", at: 0)
        let words = ["a", "b", "", "c d", "e"]
        for step in 0..<3000 {
            let lineCount = Int.random(in: 0...8, using: &generator)
            let text = (0..<lineCount).map { _ in words.randomElement(using: &generator)! }.joined(separator: "\n")
            marks.update(text: text, at: Double(step))
            XCTAssertEqual(marks.lines.count, marks.times.count)
        }
    }
}
