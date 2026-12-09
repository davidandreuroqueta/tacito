import XCTest

@testable import TacitoCore

final class FolderNamesTests: XCTestCase {
    func testFolderNames() {
        let date = Date(timeIntervalSince1970: 1_795_000_000)
        let folder = FolderNames.folder(
            date: date, title: "RE: Comité de inversiones / Q4", timeZone: TimeZone(identifier: "Europe/Madrid")!)
        XCTAssertTrue(folder.hasSuffix("_Comité-de-inversiones-Q4"), folder)
        XCTAssertEqual(FolderNames.clean("   "), "Meeting")
    }

    func testTheDayIsGregorianWhateverTheUserCalendar() {
        let date = Date(timeIntervalSince1970: 1_795_000_000)
        let madrid = TimeZone(identifier: "Europe/Madrid")!
        XCTAssertEqual(FolderNames.day(date, timeZone: madrid), "2026-11-18")
        let formatter = FolderNames.fixedFormat("yyyy", timeZone: madrid)
        XCTAssertEqual(formatter.calendar.identifier, .gregorian)
        XCTAssertEqual(formatter.locale.identifier, "en_US_POSIX")
    }
}
