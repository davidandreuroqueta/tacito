import XCTest

@testable import TacitoCore

final class MeetingTranscriptTests: XCTestCase {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    private func turn(
        _ speaker: String, _ start: Double, _ end: Double, _ text: String, me: Bool = false, track: String? = nil
    ) -> Turn {
        Turn(speaker: speaker, start: start, end: end, text: text, isMe: me, track: track)
    }

    func testReadMergesConsecutiveLinesOfTheSameSpeakerAndTrack() {
        let turns = MeetingTranscript.read(
            data(
                #"""
                [{"start": 0.1, "end": 1, "speaker": "Sam", "text": "Hello", "track": "me"},
                 {"start": 1.2, "end": 2, "speaker": "Sam", "text": " there ", "track": "me"},
                 {"start": 2.5, "end": 3, "speaker": "Speaker 1", "text": "Hi", "track": "others", "voice": "Speaker 1"},
                 {"start": 3.5, "end": 4, "speaker": "Sam", "text": "", "track": "me"},
                 {"start": 4.5, "end": 5, "speaker": "Sam", "text": "Bye", "track": "me"}]
                """#), me: "Sam")
        XCTAssertEqual(turns.map(\.text), ["Hello there", "Hi", "Bye"])
        XCTAssertEqual(turns.map(\.end), [2, 3, 5])
        XCTAssertEqual(turns.map(\.track), ["me", "others", "me"])
        XCTAssertEqual(turns.map(\.isMe), [true, false, true])
        XCTAssertEqual(turns.map(\.id), [0, 1, 2])
    }

    func testTheSameNameOnTwoTracksStaysApart() {
        let turns = MeetingTranscript.turns([
            turn("Room", 0, 1, "a", track: "room"), turn("Room", 1, 2, "b", track: "others"),
        ])
        XCTAssertEqual(turns.count, 2)
    }

    func testReadFallsBackToTheVoiceAndToleratesMissingEndAndTrack() {
        let turns = MeetingTranscript.read(
            data(#"[{"start": 3, "speaker": " ", "text": "Hi", "voice": "Speaker 2"}]"#), me: "Me")
        XCTAssertEqual(turns.first?.speaker, "Speaker 2")
        XCTAssertEqual(turns.first?.end, 3)
        XCTAssertNil(turns.first?.track)
    }

    func testReadUpgradesTheOldKeysAndSkipsBrokenLines() {
        let turns = MeetingTranscript.read(
            data(
                #"""
                [{"a": 1.5, "b": 3, "quien": "Yo", "texto": "hola", "voz": "Persona 1"},
                 {"start": 4, "speaker": null, "text": "sin nombre", "voice": "Persona 2"},
                 {"start": "x", "speaker": "Yo", "text": "rota"},
                 {"start": true, "speaker": "Yo", "text": "rota"},
                 7,
                 {"start": 9, "end": 10, "speaker": "Ana", "text": "fin"}]
                """#), me: "Yo")
        XCTAssertEqual(turns.map(\.text), ["hola", "sin nombre", "fin"])
        XCTAssertEqual(turns.map(\.speaker), ["Yo", "Persona 2", "Ana"])
        XCTAssertEqual(turns.first?.end, 3)
        XCTAssertEqual(turns.first?.isMe, true)
    }

    func testReadIgnoresAnotherFormat() {
        XCTAssertEqual(MeetingTranscript.read(data(#"{"turns": []}"#), me: "Me"), [])
        XCTAssertEqual(MeetingTranscript.read(data("not json"), me: "Me"), [])
    }

    func testReadsTheContractSample() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sample = try Data(contentsOf: root.appendingPathComponent("ContractSamples/transcript.json"))
        let lines = MeetingTranscript.lines(sample, me: "Sam Taylor")
        XCTAssertEqual(lines.map(\.track), ["me", "others", "others"])
        let turns = MeetingTranscript.read(sample, me: "Sam Taylor")
        XCTAssertEqual(turns.count, 3)
        XCTAssertTrue(turns[0].isMe)
        XCTAssertEqual(MeetingTranscript.speakers(turns), ["Sam Taylor", "Speaker 1", "Speaker 2"])
    }

    func testEachLinePlaysItsOwnTrack() {
        let files = ["me.m4a", "others.m4a", "meta.json"]
        XCTAssertEqual(
            MeetingTranscript.track(of: turn("Sam", 0, 1, "x", me: true, track: "me"), files: files), "me.m4a")
        XCTAssertEqual(
            MeetingTranscript.track(of: turn("Alice", 0, 1, "x", track: "others"), files: files), "others.m4a")
        XCTAssertEqual(MeetingTranscript.track(of: turn("Sam", 0, 1, "x", me: true), files: files), "me.m4a")
        XCTAssertEqual(MeetingTranscript.track(of: turn("Alice", 0, 1, "x"), files: files), "others.m4a")
        XCTAssertEqual(
            MeetingTranscript.track(of: turn("Bob", 0, 1, "x", track: "room"), files: ["room.m4a"]), "room.m4a")
        XCTAssertEqual(MeetingTranscript.track(of: turn("Bob", 0, 1, "x"), files: ["room.wav"]), "room.wav")
        XCTAssertNil(MeetingTranscript.track(of: turn("Bob", 0, 1, "x"), files: ["meta.json"]))
    }

    func testTheCueStartsJustBeforeTheLineAndStopsAfterIt() {
        let cue = MeetingTranscript.cue(for: turn("Alice", 24.15, 39.76, "x", track: "others"), files: ["others.m4a"])
        XCTAssertEqual(cue?.file, "others.m4a")
        XCTAssertEqual(cue?.start ?? 0, 23.85, accuracy: 0.001)
        XCTAssertEqual(cue?.seconds ?? 0, 39.76 + MeetingTranscript.tail - 23.85, accuracy: 0.001)
        let first = MeetingTranscript.cue(for: turn("Alice", 0.1, 0.1, "x"), files: ["others.m4a"])
        XCTAssertEqual(first?.start, 0)
        XCTAssertEqual(first?.seconds, 1)
        XCTAssertNil(MeetingTranscript.cue(for: turn("Alice", 0, 1, "x"), files: []))
    }

    func testASecondSnapsToTheLineBeingSpoken() {
        let lines = [
            turn("Alice", 0.45, 8.17, "a"), turn("Sam", 8.3, 13, "b", me: true), turn("Alice", 8.43, 22.42, "c"),
            turn("Bob", 30, 31, ""), turn("Sam", 40, 45, "d", me: true),
        ]
        XCTAssertEqual(MeetingTranscript.line(at: 10, in: lines)?.text, "c")
        XCTAssertEqual(MeetingTranscript.line(at: 5, in: lines)?.text, "a")
        XCTAssertEqual(MeetingTranscript.line(at: 30.5, in: lines)?.text, "d")
        XCTAssertEqual(MeetingTranscript.line(at: 36, in: lines)?.text, "d")
        XCTAssertNil(MeetingTranscript.line(at: 3, in: []))
    }

    func testColorIndexIsStableAndKeepsZeroForMe() {
        XCTAssertEqual(MeetingTranscript.colorIndex(of: "Sam", isMe: true), 0)
        let alice = MeetingTranscript.colorIndex(of: "Alice Martin", isMe: false)
        XCTAssertEqual(alice, MeetingTranscript.colorIndex(of: "Alice Martin", isMe: false))
        for name in ["Alice", "Bob", "Carol", "Dan", "Eve", "Ñandú", ""] {
            let index = MeetingTranscript.colorIndex(of: name, isMe: false)
            XCTAssertTrue((1..<MeetingTranscript.paletteSize).contains(index), name)
        }
    }

    func testMatchingFiltersByTextOrSpeakerIgnoringCaseAndAccents() {
        let turns = [turn("Alice", 0, 1, "El alojamiento va aparte"), turn("Bob", 1, 2, "Licencia")]
        XCTAssertEqual(MeetingTranscript.matching(turns, query: "  "), turns)
        XCTAssertEqual(MeetingTranscript.matching(turns, query: "ALOJAMIENTO").map(\.speaker), ["Alice"])
        XCTAssertEqual(MeetingTranscript.matching(turns, query: "bob").map(\.speaker), ["Bob"])
        XCTAssertEqual(MeetingTranscript.matching(turns, query: "licéncia").map(\.speaker), ["Bob"])
    }
}

final class AssistantTests: XCTestCase {
    func testTheQuestionGoesByStandardInputAndNotInTheArguments() {
        XCTAssertEqual(
            Assistant.arguments(folder: nil, session: "abc12345-x"), ["ask", "--session", "abc12345-x", "-"])
        XCTAssertEqual(
            Assistant.arguments(folder: "/m/a", session: "abc12345-x"),
            ["ask", "--folder", "/m/a", "--session", "abc12345-x", "-"])
        XCTAssertEqual(Assistant.input(question: "¿Qué?"), Data("¿Qué?".utf8))
    }

    func testEachChatHasItsSession() throws {
        XCTAssertEqual(Assistant.endSession("abc12345"), ["ask", "--end-session", "abc12345"])
        let session = Assistant.newSession()
        XCTAssertEqual(session.count, 36)
        XCTAssertEqual(session, session.lowercased())
        XCTAssertNotEqual(session, Assistant.newSession())
        let response = try PipelineCommand.parse(
            AskResponse.self,
            output:
                #"{"ok": true, "answer": "x", "sources": [], "session": {"id": "s", "turns": 2, "context_chars": 41000, "new_meetings": 0, "reset": false}}"#,
            code: 0
        ).get()
        XCTAssertEqual(
            response.session, AskSession(id: "s", turns: 2, contextChars: 41000, newMeetings: 0, reset: false))
    }

    func testTheQuestionIsCapped() {
        let long = String(repeating: "a", count: Assistant.maxQuestion + 50)
        XCTAssertEqual(Assistant.input(question: long).count, Assistant.maxQuestion)
        let emoji = String(decoding: Assistant.input(question: String(repeating: "👍🏽", count: 2000)), as: UTF8.self)
        XCTAssertEqual(emoji.unicodeScalars.count, Assistant.maxQuestion)
    }

    func testGlossaryArguments() {
        XCTAssertEqual(Assistant.glossaryList, ["glossary", "list"])
        XCTAssertEqual(Assistant.glossaryArguments(add: "IBKR"), ["glossary", "add", "IBKR"])
        XCTAssertEqual(Assistant.glossaryArguments(remove: "IBKR"), ["glossary", "remove", "IBKR"])
    }

    func testAskAndGlossaryResponsesParse() {
        let ask = PipelineCommand.parse(
            AskResponse.self,
            output:
                #"{"ok": true, "answer": "- Done", "sources": [{"folder": "/m/a", "title": "Acme", "date": "2026-12-02 10:00"}]}"#,
            code: 0)
        XCTAssertEqual(
            ask,
            .success(
                AskResponse(
                    answer: "- Done", sources: [AskSource(folder: "/m/a", title: "Acme", date: "2026-12-02 10:00")])))
        let glossary = PipelineCommand.parse(
            GlossaryResponse.self, output: #"{"ok": true, "terms": ["IBKR"], "base": []}"#, code: 0)
        XCTAssertEqual(glossary, .success(GlossaryResponse(terms: ["IBKR"], base: [])))
        let failed = PipelineCommand.parse(
            AskResponse.self, output: #"{"ok": false, "error": "no model"}"#, code: 1)
        XCTAssertEqual(failed, .failure(CommandFailure("no model")))
    }
}

final class HomeLogicTests: XCTestCase {
    func testGreetingMoments() {
        XCTAssertEqual(Greeting.moment(hour: 4), .evening)
        XCTAssertEqual(Greeting.moment(hour: 5), .morning)
        XCTAssertEqual(Greeting.moment(hour: 11), .morning)
        XCTAssertEqual(Greeting.moment(hour: 12), .afternoon)
        XCTAssertEqual(Greeting.moment(hour: 19), .afternoon)
        XCTAssertEqual(Greeting.moment(hour: 20), .evening)
        XCTAssertEqual(Greeting.moment(hour: 23), .evening)
    }

    private func meeting(_ folder: String, _ date: String) -> SearchResult {
        SearchResult(
            folder: folder, title: folder, date: date, durationMin: nil, app: nil, participants: nil, snippet: nil)
    }

    func testMeetingsAreGroupedByConsecutiveDays() {
        let groups = MeetingDays.group(
            [
                meeting("a", "2026-12-11 10:00"), meeting("b", "2026-12-11 09:00"),
                meeting("c", "2026-12-10 16:00"), meeting("d", "2026-12-02 10:00"),
            ], today: "2026-12-11", yesterday: "2026-12-10")
        XCTAssertEqual(groups.map(\.label), [.today, .yesterday, .day("2026-12-02")])
        XCTAssertEqual(groups.map { $0.meetings.map(\.folder) }, [["a", "b"], ["c"], ["d"]])
        XCTAssertEqual(groups.map(\.id), ["2026-12-11", "2026-12-10", "2026-12-02"])
        XCTAssertEqual(MeetingDays.group([], today: "x", yesterday: "y"), [])
    }
}
