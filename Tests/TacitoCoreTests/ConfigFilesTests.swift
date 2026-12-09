import XCTest

@testable import TacitoCore

final class ConfigFilesTests: XCTestCase {
    func testConfigFilesReadTodayFirstThenLegacy() {
        let today = "/new/voices.json"
        let legacy = "/old/voces.json"
        XCTAssertEqual(ConfigFiles.readable(today, legacy: legacy, exists: { _ in true }), today)
        XCTAssertEqual(ConfigFiles.readable(today, legacy: legacy, exists: { $0 == legacy }), legacy)
        XCTAssertEqual(ConfigFiles.readable(today, legacy: legacy, exists: { _ in false }), today)
        XCTAssertTrue(ConfigFiles.path("voices.json").hasSuffix("/.config/tacito/voices.json"))
        XCTAssertTrue(ConfigFiles.legacyPath("voices.json").hasSuffix("/.config/reuniones/voces.json"))
        XCTAssertTrue(ConfigFiles.legacyPath("today-agenda.json").hasSuffix("/.config/reuniones/agenda-hoy.json"))
    }

    func testAgendaIsWrittenWithTodaysKeys() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Madrid"))
        let now = Date(timeIntervalSince1970: 1_795_000_000)
        let event = DayEvent(
            title: "Review", start: now, end: now.addingTimeInterval(1800), participants: ["Alice Martin"])
        let data = try XCTUnwrap(Agenda.data(Agenda.build([event], now: now, timeZone: zone)))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["date", "generated_at", "events"])
        XCTAssertEqual(
            Set(try XCTUnwrap((object["events"] as? [[String: Any]])?.first).keys),
            ["title", "start", "end", "participants"])
    }
}
