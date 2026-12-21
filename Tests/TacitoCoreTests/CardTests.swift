import XCTest

@testable import TacitoCore

final class CardTests: XCTestCase {
    static let cardsOutput = oneLine(
        #"""
        {"ok": true, "modo": "cards", "cards": [
          {"plugin": "issue-keys", "event": "live.segments", "id": "ACME-12", "title": "ACME-12",
           "subtitle": "Mentioned by Bob Chen", "fields": [{"label": "Estado", "value": "En curso"}],
           "url": "file:///etc/passwd", "state": "weird", "at_s": 12.0},
          {"plugin": "issue-keys", "event": "meeting.processed", "id": "ACME-31", "url": "https://example.test/f", "state": "pending"}
        ]}
        """#)

    func testCardsResponse() throws {
        let response = try PipelineCommand.parse(CardsResponse.self, output: Self.cardsOutput, code: 0).get()
        XCTAssertEqual(response.cards.count, 2)
        let first = response.cards[0]
        XCTAssertNil(first.link)
        XCTAssertEqual(first.state, .ok)
        XCTAssertEqual(first.key, "issue-keys/live.segments/ACME-12")
        XCTAssertEqual(first.fields, [CardField(label: "Estado", value: "En curso")])
        XCTAssertEqual(first.atSeconds, 12)
        let second = response.cards[1]
        XCTAssertEqual(second.link?.absoluteString, "https://example.test/f")
        XCTAssertEqual(second.state, .pending)
        XCTAssertNil(second.title)
        XCTAssertTrue(second.fields.isEmpty)
    }

    func testCardTolerantDecoding() throws {
        let card = try JSONDecoder().decode(Card.self, from: Data("{}".utf8))
        XCTAssertEqual(card.key, "//")
        XCTAssertEqual(card.state, .ok)
        XCTAssertNil(
            PipelineCommand.read([Card].self, Data(#"[{"id": "a", "url": "javascript:alert(1)"}]"#.utf8))?.first?.link)
    }

    func testTheSameIdInAnotherEventIsAnotherCard() {
        XCTAssertNotEqual(
            Card(plugin: "issue-keys", event: "live.segments", id: "ACME-12").key,
            Card(plugin: "issue-keys", event: "meeting.processed", id: "ACME-12").key)
    }

    func testCardsArguments() {
        XCTAssertEqual(LiveTranscript.cardsArguments(folder: "/c"), ["live", "/c", "--cards"])
        XCTAssertEqual(LiveTranscript.cardsFile, "live/cards.json")
    }

}
