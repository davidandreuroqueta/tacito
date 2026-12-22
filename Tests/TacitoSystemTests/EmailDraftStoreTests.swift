import TacitoCore
import XCTest

@testable import TacitoSystem

final class EmailDraftStoreTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appendingPathComponent("email.md") }
    private var saved: String? { try? String(contentsOf: file, encoding: .utf8) }
    private let written = EmailDraft(subject: "Plan", body: "Hello Ana")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func edited(_ body: String) -> EmailDraft { EmailDraft(subject: "Plan", body: body) }

    func testReadsTheDraftOfTheMeeting() throws {
        XCTAssertNil(EmailDraftStore(folder: folder).draft)
        try Data("Subject: Plan\n\nHello Ana\n".utf8).write(to: file)
        XCTAssertEqual(EmailDraftStore(folder: folder).draft, written)
    }

    func testAnEditIsSavedOnItsOwnAfterAPause() throws {
        let store = EmailDraftStore(folder: folder, delay: 0.05)
        store.replace(with: written)
        store.edit(edited("Hello Ana, thanks"))
        XCTAssertEqual(saved, "Subject: Plan\n\nHello Ana\n")
        let pause = expectation(description: "saved")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { pause.fulfill() }
        wait(for: [pause], timeout: 5)
        XCTAssertEqual(saved, "Subject: Plan\n\nHello Ana, thanks\n")
    }

    func testLeavingTheMeetingSavesTheEditAtOnce() {
        let store = EmailDraftStore(folder: folder, delay: 60)
        store.replace(with: written)
        store.edit(edited("Hello Ana, thanks"))
        store.saveNow()
        XCTAssertEqual(EmailDraftStore(folder: folder).draft?.body, "Hello Ana, thanks")
    }

    func testWithoutEditsNothingIsWritten() throws {
        try Data("Subject: Plan\n\nHello Ana\n\n\n".utf8).write(to: file)
        let store = EmailDraftStore(folder: folder)
        store.edit(written)
        store.saveNow()
        XCTAssertEqual(saved, "Subject: Plan\n\nHello Ana\n\n\n")
    }

    func testANewDraftReplacesAnEditThatWasNotSavedYet() {
        let store = EmailDraftStore(folder: folder, delay: 60)
        store.replace(with: written)
        store.edit(edited("Half an edit"))
        store.replace(with: edited("Second version"))
        store.saveNow()
        XCTAssertEqual(saved, "Subject: Plan\n\nSecond version\n")
        XCTAssertEqual(store.draft?.body, "Second version")
    }

    func testOnlyADraftNobodyTouchedIsReplacedWithoutAsking() {
        let store = EmailDraftStore(folder: folder, delay: 60)
        XCTAssertFalse(store.mayHoldEdits)
        store.replace(with: written)
        XCTAssertFalse(store.mayHoldEdits)
        store.edit(written)
        XCTAssertFalse(store.mayHoldEdits)
        store.edit(edited("Hello Ana, thanks"))
        XCTAssertTrue(store.mayHoldEdits)
        store.saveNow()
        XCTAssertTrue(EmailDraftStore(folder: folder).mayHoldEdits)
    }

    func testAFailedSaveIsReportedAndTriedAgain() throws {
        let store = EmailDraftStore(folder: folder, delay: 60)
        store.replace(with: written)
        var problems: [String] = []
        store.onProblem = { problems.append($0.english) }
        try FileManager.default.removeItem(at: folder)
        store.edit(edited("Hello Ana, thanks"))
        store.saveNow()
        XCTAssertEqual(problems.count, 1)
        XCTAssertTrue(problems[0].hasPrefix("I could not save the email draft:"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store.saveNow()
        XCTAssertEqual(saved, "Subject: Plan\n\nHello Ana, thanks\n")
    }
}
