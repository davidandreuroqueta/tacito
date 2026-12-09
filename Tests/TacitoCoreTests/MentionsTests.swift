import XCTest

@testable import TacitoCore

final class MentionsTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    let origin = Date(timeIntervalSince1970: 2_000_000)

    func testMentionsFromTranscribe() throws {
        let output =
            #"{"ok": true, "mode": "transcribe", "busy": false, "at_s": 341.3, "covered_until": 341.3, "transcribed": 341.3, "seconds": 19.9, "new_mentions": [{"at_s": 319.09, "text": "Igualmente, Sam.", "reason": "name"}]}"#
        let catchUp = try PipelineCommand.parse(CatchUp.self, output: output, code: 0).get()
        XCTAssertEqual(catchUp.coveredUntil, 341.3)
        XCTAssertEqual(catchUp.mentions.map(\.reason), ["name"])
        let busy = try PipelineCommand.parse(
            CatchUp.self, output: #"{"ok": true, "mode": "transcribe", "busy": true}"#, code: 0
        ).get()
        XCTAssertTrue(busy.mentions.isEmpty)
        XCTAssertNil(busy.coveredUntil)
    }

    func testChipLastsSixtySeconds() {
        var notice = NamedNotice()
        XCTAssertNil(notice.visible(now: origin))
        notice.receive([], now: origin)
        XCTAssertNil(notice.visible(now: origin))
        let question = Mention(atSeconds: 120, text: "¿Tú qué opinas?", reason: "question")
        let naming = Mention(atSeconds: 319.09, text: "Igualmente, Sam.", reason: "name")
        notice.receive([naming, question], now: origin)
        XCTAssertEqual(notice.visible(now: origin + 59), naming)
        XCTAssertNil(notice.visible(now: origin + 60))
        XCTAssertEqual(notice.mention, naming)
        notice.receive([question], now: origin + 100)
        XCTAssertEqual(notice.visible(now: origin + 130), question)
        XCTAssertEqual(NamedNotice.chip(naming), "Te han nombrado · 5:19")
    }
}
