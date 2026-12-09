import XCTest

@testable import TacitoCore

final class LogTextTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    func testAPhraseKeepsItsEnglishTextWhateverTheLanguage() {
        let phrase = L10n.phrase("did not answer in %lld s", 5)
        XCTAssertEqual(phrase.english, "did not answer in 5 s")
        XCTAssertNotEqual(phrase.text, phrase.english)
    }

    func testFailuresLogInEnglishAndShowTheLocalizedText() {
        let failure = CommandFailure(L10n.phrase("the pipeline did not say why"))
        XCTAssertEqual(failure.english, "the pipeline did not say why")
        XCTAssertNotEqual(failure.message, failure.english)
        XCTAssertEqual(CommandFailure("boom").english, "boom")
    }

    func testConfigProblemsLogInEnglish() {
        XCTAssertEqual(
            ConfigProblem.invalidJSON(path: "/c.json").english,
            "/c.json is not valid JSON; using the last valid settings")
        XCTAssertEqual(
            ConfigProblem.invalidValues(path: "/c.json", keys: ["max_hours"]).english,
            "/c.json has invalid values (max_hours); those keep their last valid value")
    }

    func testStopReasonsLogTheirCase() {
        XCTAssertEqual(StopReason.byHand.rawValue, "stopped by hand")
        XCTAssertEqual(StopReason.discarded.rawValue, "discarded")
        XCTAssertNotEqual(StopReason.meetingEnded.description, StopReason.meetingEnded.rawValue)
    }

    func testNestedArgumentsAndSystemErrorsStayEnglish() {
        let missing = NSError(
            domain: NSCocoaErrorDomain, code: 4,
            userInfo: [NSFilePathErrorKey: "/venv/python", NSLocalizedDescriptionKey: "El archivo no existe."])
        let phrase = L10n.phrase("the pipeline does not start: %@", PhraseArgument(missing))
        XCTAssertEqual(phrase.english, "the pipeline does not start: NSCocoaErrorDomain 4 /venv/python")
        XCTAssertTrue(phrase.text.contains("El archivo no existe."))
        let tagged = NSError(
            domain: "Tacito", code: -1,
            userInfo: [NSLocalizedDescriptionKey: "sin micrófono", PhraseArgument.englishKey: "no microphone"])
        XCTAssertEqual(PhraseArgument.english(of: tagged), "no microphone")
        XCTAssertEqual(
            (L10n.phrase("Login: %@", PhraseArgument(tagged)) + Phrase(verbatim: ".")).english, "Login: no microphone.")
    }
}
