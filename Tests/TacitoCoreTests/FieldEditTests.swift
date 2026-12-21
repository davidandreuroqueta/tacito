import XCTest

@testable import TacitoCore

final class FieldEditTests: XCTestCase {
    func testLeavingAFieldSavesOnlyWhatWasTyped() {
        var edit = FieldEdit("haiku")
        XCTAssertNil(edit.leave())
        edit.text = " opus "
        XCTAssertEqual(edit.leave(), "opus")
        XCTAssertNil(edit.leave())
    }

    func testAChoiceFromTheMenuWinsOverTheTextOfTheField() {
        var edit = FieldEdit("haiku")
        edit.show("sonnet")
        XCTAssertEqual(edit.text, "sonnet")
        XCTAssertNil(edit.leave())
        edit.text = "hai"
        edit.show("opus")
        XCTAssertEqual(edit.text, "opus")
        XCTAssertNil(edit.leave())
    }

    func testWhatIsTypedWhileSavingStays() {
        var edit = FieldEdit("")
        edit.text = "Acme"
        XCTAssertEqual(edit.submit(over: ""), "Acme")
        edit.text = "Acme Ltd"
        edit.show("Acme")
        XCTAssertEqual(edit.text, "Acme Ltd")
        XCTAssertEqual(edit.leave(), "Acme Ltd")
    }

    func testReturnTriesAgainAfterAFailedSave() {
        var edit = FieldEdit("old")
        edit.text = "new"
        XCTAssertEqual(edit.leave(), "new")
        XCTAssertNil(edit.leave())
        XCTAssertEqual(edit.submit(over: "old"), "new")
        XCTAssertNil(edit.submit(over: "new"))
    }

    func testAFieldCanKeepItsSpaces() {
        var edit = FieldEdit("", keepsSpaces: true)
        edit.text = " k ey "
        XCTAssertEqual(edit.submit(over: ""), " k ey ")
    }

    func testAKeyIsForgottenOnceItIsSaved() {
        var edit = FieldEdit("", keepsSpaces: true)
        edit.text = "fake-value"
        XCTAssertEqual(edit.leave(), "fake-value")
        edit.clear()
        XCTAssertEqual(edit.text, "")
        XCTAssertNil(edit.leave())
    }
}
