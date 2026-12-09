import XCTest

@testable import TacitoCore

final class L10nTests: XCTestCase {
    override func tearDown() { L10n.language = nil }

    func testForcedEnglishReturnsTheKey() {
        L10n.language = "en"
        XCTAssertEqual(L10n.text("Settings"), "Settings")
    }

    func testForcedSpanish() {
        L10n.language = "es"
        XCTAssertEqual(L10n.text("Settings"), "Ajustes")
    }

    func testArguments() {
        L10n.language = "es"
        XCTAssertEqual(L10n.text("Recognized (%lld %%)", 87), "Reconocida (87 %)")
    }

    func testPluralInBothLanguages() {
        L10n.language = "en"
        XCTAssertEqual(L10n.text("%lld meetings", 1), "1 meeting")
        XCTAssertEqual(L10n.text("%lld meetings", 3), "3 meetings")
        L10n.language = "es"
        XCTAssertEqual(L10n.text("%lld meetings", 1), "1 reunión")
        XCTAssertEqual(L10n.text("%lld meetings", 3), "3 reuniones")
    }

    func testSpanishPluralsHaveOneAndOther() {
        L10n.language = "es"
        XCTAssertEqual(L10n.text("%lld results", 1), "1 resultado")
        XCTAssertEqual(L10n.text("%lld results", 4), "4 resultados")
        XCTAssertEqual(L10n.text("%lld people", 1), "1 persona")
        XCTAssertEqual(L10n.text("%lld people", 4), "4 personas")
        XCTAssertEqual(L10n.text(" · %lld participants", 1), " · 1 participante")
        XCTAssertEqual(L10n.text(" · %lld participants", 4), " · 4 participantes")
        XCTAssertEqual(L10n.text("%lld meetings found", 1), "1 reunión")
        XCTAssertEqual(L10n.text("%lld meetings found", 4), "4 reuniones")
        XCTAssertEqual(L10n.text("%lld untouched goals", 1), "1 objetivo sin tocar")
        XCTAssertEqual(L10n.text("%lld untouched goals", 4), "4 objetivos sin tocar")
    }

    func testUnknownKeyComesBackAsIs() {
        L10n.language = "es"
        XCTAssertEqual(L10n.text("Not in the catalog"), "Not in the catalog")
    }

    func testUnknownLanguageFallsBackToEnglish() {
        L10n.language = "ca"
        XCTAssertEqual(L10n.text("Settings"), "Settings")
    }
}
