import XCTest

@testable import TacitoCore

final class MeetingTranscriptTests: XCTestCase {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    func testReadMergesConsecutiveTurnsOfTheSameSpeaker() {
        let turns = MeetingTranscript.read(
            data(
                #"""
                [{"start": 0.1, "end": 1, "speaker": "Sam", "text": "Hello"},
                 {"start": 1.2, "end": 2, "speaker": "Sam", "text": " there "},
                 {"start": 2.5, "end": 3, "speaker": "Speaker 1", "text": "Hi", "voice": "Speaker 1"},
                 {"start": 3.5, "end": 4, "speaker": "Sam", "text": ""},
                 {"start": 4.5, "end": 5, "speaker": "Sam", "text": "Bye"}]
                """#), me: "Sam")
        XCTAssertEqual(
            turns,
            [
                Turn(speaker: "Sam", start: 0.1, text: "Hello there", isMe: true),
                Turn(speaker: "Speaker 1", start: 2.5, text: "Hi", isMe: false),
                Turn(speaker: "Sam", start: 4.5, text: "Bye", isMe: true),
            ])
    }

    func testReadFallsBackToTheVoiceWhenTheSpeakerIsBlank() {
        let turns = MeetingTranscript.read(
            data(#"[{"start": 0, "end": 1, "speaker": " ", "text": "Hi", "voice": "Speaker 2"}]"#), me: "Me")
        XCTAssertEqual(turns.first?.speaker, "Speaker 2")
    }

    func testReadIgnoresAnotherFormat() {
        XCTAssertEqual(MeetingTranscript.read(data(#"{"turns": []}"#), me: "Me"), [])
        XCTAssertEqual(MeetingTranscript.read(data("not json"), me: "Me"), [])
    }

    func testReadsTheContractSample() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sample = try Data(contentsOf: root.appendingPathComponent("ContractSamples/transcript.json"))
        let turns = MeetingTranscript.read(sample, me: "Sam Taylor")
        XCTAssertEqual(turns.count, 3)
        XCTAssertTrue(turns[0].isMe)
        XCTAssertEqual(MeetingTranscript.speakers(turns), ["Sam Taylor", "Speaker 1", "Speaker 2"])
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
        let turns = [
            Turn(speaker: "Alice", start: 0, text: "El alojamiento va aparte", isMe: false),
            Turn(speaker: "Bob", start: 1, text: "Licencia", isMe: false),
        ]
        XCTAssertEqual(MeetingTranscript.matching(turns, query: "  "), turns)
        XCTAssertEqual(MeetingTranscript.matching(turns, query: "ALOJAMIENTO").map(\.speaker), ["Alice"])
        XCTAssertEqual(MeetingTranscript.matching(turns, query: "bob").map(\.speaker), ["Bob"])
        XCTAssertEqual(MeetingTranscript.matching(turns, query: "licéncia").map(\.speaker), ["Bob"])
    }
}

final class AssistantTests: XCTestCase {
    func testArgumentsWithoutFolderOrHistory() {
        XCTAssertEqual(Assistant.arguments(question: "What?", folder: nil, history: []), ["ask", "What?"])
    }

    func testArgumentsCarryTheFolderAndTheLastAnsweredTurns() throws {
        var messages: [ChatMessage] = []
        for index in 0..<6 {
            messages.append(ChatMessage(id: index * 3, role: .user, text: "q\(index)"))
            messages.append(ChatMessage(id: index * 3 + 1, role: .assistant, text: "a\(index)"))
        }
        messages.append(ChatMessage(id: 99, role: .user, text: "unanswered"))
        let arguments = Assistant.arguments(question: "Next", folder: "/m/a", history: messages)
        XCTAssertEqual(Array(arguments.prefix(4)), ["ask", "Next", "--folder", "/m/a"])
        XCTAssertEqual(arguments[4], "--history")
        let history = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(arguments[5].utf8)) as? [[String: String]])
        XCTAssertEqual(history.count, Assistant.historyTurns)
        XCTAssertEqual(history.first, ["question": "q2", "answer": "a2"])
        XCTAssertEqual(history.last, ["question": "q5", "answer": "a5"])
    }

    func testFailuresDropTheirQuestionFromTheHistory() {
        let messages = [
            ChatMessage(id: 1, role: .user, text: "broken"),
            ChatMessage(id: 2, role: .failure, text: "error"),
            ChatMessage(id: 3, role: .assistant, text: "orphan"),
            ChatMessage(id: 4, role: .user, text: "ok"),
            ChatMessage(id: 5, role: .assistant, text: "yes"),
        ]
        let pairs = Assistant.pairs(messages)
        XCTAssertEqual(pairs.map(\.question), ["ok"])
        XCTAssertEqual(pairs.map(\.answer), ["yes"])
    }

    func testTheQuestionIsCapped() {
        let long = String(repeating: "a", count: Assistant.maxQuestion + 50)
        XCTAssertEqual(Assistant.arguments(question: long, folder: nil, history: [])[1].count, Assistant.maxQuestion)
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
