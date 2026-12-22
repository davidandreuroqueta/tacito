import XCTest

@testable import TacitoCore

final class PhoneMeetingTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    override func setUp() { L10n.language = "en" }
    override func tearDown() { L10n.language = nil }

    private func sample(_ name: String) throws -> String {
        let file = Self.root.appendingPathComponent("Tests/ContractSamples/\(name).json")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    func testReadsTheAnswerOfTheImportCommand() throws {
        let kickoff = ImportedMeeting(
            folder: "/path/to/meetings/2026-12-03_0900_Globex-kickoff", title: "Globex kickoff")
        XCTAssertEqual(PhoneMeeting.outcome(output: try sample("stdout-import"), code: 0), .imported(kickoff))
        XCTAssertEqual(
            PhoneMeeting.outcome(output: try sample("stdout-import-refused"), code: 1), .anotherKindOfFile)
    }

    func testAMeetingAlreadyInTheArchiveIsToldApartEvenIfItsTranscriptionFailed() {
        let output = #"{"folder": "/m/a", "state": "error", "title": "Visit", "already_imported": true}"#
        let there = ImportedMeeting(folder: "/m/a", title: "Visit")
        XCTAssertEqual(PhoneMeeting.outcome(output: "log line\n" + output + "\n", code: 1), .alreadyThere(there))
    }

    func testAnAnswerOfAnOlderPipelineCountsAsNew() {
        XCTAssertEqual(
            PhoneMeeting.outcome(output: #"{"folder": "/m/visit", "state": "recorded", "title": null}"#, code: 0),
            .imported(ImportedMeeting(folder: "/m/visit", title: "visit")))
    }

    func testOtherFailuresKeepTheirReason() {
        XCTAssertEqual(
            PhoneMeeting.outcome(
                output: #"{"folder": null, "state": "error", "error": "no space left", "reason": null}"#, code: 1),
            .failed(Phrase(verbatim: "no space left")))
        XCTAssertEqual(
            PhoneMeeting.outcome(output: #"{"error": "no queda sitio", "error_en": "no space left"}"#, code: 1),
            .failed(Phrase(text: "no queda sitio", english: "no space left")))
        XCTAssertEqual(
            PhoneMeeting.outcome(output: "{}", code: 1), .failed(Phrase(verbatim: "the pipeline did not say why")))
        XCTAssertEqual(
            PhoneMeeting.outcome(output: "", code: 1),
            .failed(Phrase(verbatim: "the pipeline finished with code 1 without answering")))
    }

    func testOnlyFilesWithTheExtensionAreMeetings() {
        XCTAssertTrue(PhoneMeeting.isMeeting(URL(fileURLWithPath: "/d/Visit (1).TACITO")))
        XCTAssertFalse(PhoneMeeting.isMeeting(URL(fileURLWithPath: "/d/visit.zip")))
        XCTAssertFalse(PhoneMeeting.isMeeting(URL(fileURLWithPath: "/d/tacito")))
        XCTAssertFalse(PhoneMeeting.isMeeting(URL(string: "https://example.test/visit.tacito")!))
    }

    private func plist() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("Resources/Info.plist"))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    func testTheAppOpensTheTypeThatThePhoneAppExports() throws {
        let mobile = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: Data(contentsOf: Self.root.appendingPathComponent("mobile/app.json"))) as? [String: Any])
        let ios = (mobile["expo"] as? [String: Any])?["ios"] as? [String: Any]
        let phone = (ios?["infoPlist"] as? [String: Any])?["UTExportedTypeDeclarations"] as? [[String: Any]]
        let mac = try plist()
        let declared = try XCTUnwrap(mac["UTExportedTypeDeclarations"] as? [[String: Any]])
        XCTAssertEqual(declared as NSArray, try XCTUnwrap(phone) as NSArray)
        XCTAssertEqual(declared.first?["UTTypeIdentifier"] as? String, PhoneMeeting.typeIdentifier)
        let tags = declared.first?["UTTypeTagSpecification"] as? [String: [String]]
        XCTAssertEqual(tags?["public.filename-extension"], [PhoneMeeting.fileExtension])
        let documents = try XCTUnwrap(mac["CFBundleDocumentTypes"] as? [[String: Any]])
        XCTAssertEqual(documents.first?["LSItemContentTypes"] as? [String], [PhoneMeeting.typeIdentifier])
        XCTAssertEqual(documents.first?["LSHandlerRank"] as? String, "Owner")
    }
}

final class PhoneImportReportTests: XCTestCase {
    private let visit = ImportedMeeting(folder: "/m/visit", title: "Visit to the Acme plant")
    private let kickoff = ImportedMeeting(folder: "/m/kickoff", title: "Globex kickoff")

    override func setUp() { L10n.language = "en" }
    override func tearDown() { L10n.language = nil }

    private func report(_ outcomes: PhoneImportOutcome...) -> PhoneImportReport {
        PhoneImportReport(
            entries: outcomes.enumerated().map { .init(file: "\($0.offset + 1).tacito", outcome: $0.element) })
    }

    func testOneNewMeetingOpensWithoutANotice() {
        XCTAssertEqual(report(.imported(visit)).meetingToOpen, visit)
        XCTAssertNil(report(.imported(visit)).notice)
        XCTAssertFalse(report(.imported(visit)).severalMeetings)
    }

    func testAMeetingAlreadyThereOpensAndSaysSo() {
        let report = report(.alreadyThere(visit))
        XCTAssertEqual(report.meetingToOpen, visit)
        XCTAssertEqual(
            report.notice,
            ImportNotice(
                .done, "“Visit to the Acme plant” was already in Tácito, so it was not imported again."))
    }

    func testSeveralMeetingsAreCountedAndNoneIsOpened() {
        let report = report(.imported(visit), .imported(kickoff), .alreadyThere(visit))
        XCTAssertNil(report.meetingToOpen)
        XCTAssertTrue(report.severalMeetings)
        XCTAssertEqual(
            report.notice?.text.components(separatedBy: "\n"),
            [
                "2 meetings imported",
                "“Visit to the Acme plant” was already in Tácito, so it was not imported again.",
            ])
        XCTAssertEqual(report.notice?.kind, .done)
    }

    func testAProblemNamesItsFileAndTheGoodOneStillOpens() {
        let report = report(.imported(visit), .anotherKindOfFile, .failed(Phrase(verbatim: "no space left")))
        XCTAssertEqual(report.meetingToOpen, visit)
        XCTAssertEqual(report.notice?.kind, .problem)
        XCTAssertEqual(
            report.notice?.text.components(separatedBy: "\n"),
            [
                "“2.tacito” is not a meeting from the phone app, or the file is damaged. "
                    + "Nothing was imported from it.",
                "I could not import “3.tacito”: no space left",
            ])
    }

    func testALongListOfProblemsIsShortened() {
        let failed = PhoneImportOutcome.failed(Phrase(verbatim: "no space left"))
        let lines = report(failed, failed, failed, failed, failed).notice?.text.components(separatedBy: "\n")
        XCTAssertEqual(lines?.count, PhoneImportReport.maxLines + 1)
        XCTAssertEqual(lines?.last, "and 2 more")
        XCTAssertEqual(report(failed, failed, failed, failed).notice?.text.components(separatedBy: "\n").count, 4)
    }

    func testAMissingPipelineBlocksEverything() {
        let report = PhoneImportReport(entries: [], blocked: Phrase(verbatim: "Run the installer"))
        XCTAssertNil(report.meetingToOpen)
        XCTAssertEqual(report.notice, ImportNotice(.problem, "Nothing was imported. Run the installer"))
    }

    func testTheProgressCountsOnlyWhenThereAreSeveral() {
        XCTAssertEqual(
            ImportNotice.working(on: "a.tacito", position: 1, total: 1).text, "Importing “a.tacito” from the phone…")
        XCTAssertEqual(
            ImportNotice.working(on: "a.tacito", position: 2, total: 3).text,
            "Importing “a.tacito” from the phone (2 of 3)…")
    }
}
