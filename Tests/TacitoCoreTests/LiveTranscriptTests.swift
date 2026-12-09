import XCTest

@testable import TacitoCore

final class SegmentsTests: XCTestCase {
    func testSegmentsOutputFromContract() throws {
        let line =
            #"{"ok": true, "mode": "segments", "since": 300.0, "covered_until": 341.3, "segments": [{"speaker": "others", "start": 302.79, "end": 306.7, "text": "Y si nos puedes pasar el archivo, Julián…"}]}"#
        let response = try PipelineCommand.parse(SegmentsResponse.self, output: line + "\n", code: 0).get()
        XCTAssertEqual(response.since, 300)
        XCTAssertEqual(response.coveredUntil, 341.3)
        XCTAssertEqual(
            response.segments,
            [Segment(speaker: "others", start: 302.79, end: 306.7, text: "Y si nos puedes pasar el archivo, Julián…")])
        XCTAssertFalse(response.segments[0].isMe)
    }

    func testSegmentDecodesLegacyLine() throws {
        let legacy = try XCTUnwrap(Segment.read(line: #"{"quien": "Otros", "t0": 1, "t1": 2, "texto": "x"}"#))
        XCTAssertEqual(legacy, Segment(speaker: "others", start: 1, end: 2, text: "x"))
        let mine = try XCTUnwrap(Segment.read(line: #"{"quien": "Yo", "t0": 3, "t1": 4, "texto": "y"}"#))
        XCTAssertTrue(mine.isMe)
        let current = try XCTUnwrap(Segment.read(line: #"{"speaker": "me", "start": 5, "end": 6, "text": "z"}"#))
        XCTAssertEqual(current, Segment(speaker: "me", start: 5, end: 6, text: "z"))
        XCTAssertNil(Segment.read(line: #"{"quien": "Yo", "t0": 3, "t"#))
        let file = """
            {"quien": "Otros", "t0": 1, "t1": 2, "texto": "x"}
            {"speaker": "me", "start": 5, "end": 6, "text": "z"}
            {"quien": "Yo", "t0": 9
            """
        XCTAssertEqual(
            file.split(separator: "\n").compactMap { Segment.read(line: String($0)) }.map(\.text), ["x", "z"])
    }

    func testSegmentsError() {
        let result = PipelineCommand.parse(
            SegmentsResponse.self, output: #"{"ok": false, "error": "cancelled"}"#, code: 143)
        XCTAssertEqual(result, .failure(CommandFailure("cancelled")))
    }

    func testArguments() {
        XCTAssertEqual(
            LiveTranscript.segmentsArguments(folder: "/c", since: 341.27),
            ["live", "/c", "--segments", "--since", "341.3"])
        XCTAssertEqual(
            LiveTranscript.segmentsArguments(folder: "/c", since: -4), ["live", "/c", "--segments", "--since", "0.0"])
        XCTAssertEqual(LiveTranscript.panelArguments(folder: "/c"), ["live", "/c", "--mode", "panel"])
    }

    func testReadsOnlyNewMaterialWithOverlap() {
        XCTAssertEqual(LiveTranscript.nextSince(coveredUntil: 0), 0)
        XCTAssertEqual(LiveTranscript.nextSince(coveredUntil: 341.3), 311.3, accuracy: 0.001)
    }

    func testMergeOnlyAddsNewAndSorts() {
        let mine = Segment(speaker: "me", start: 10, end: 12, text: "hola")
        let earlier = Segment(speaker: "others", start: 5, end: 9, text: "buenas")
        let later = Segment(speaker: "others", start: 20, end: 22, text: "¿seguimos?")
        XCTAssertEqual(LiveTranscript.merge([mine, earlier], [mine, later]), [earlier, mine, later])
        XCTAssertEqual(LiveTranscript.merge([], [later, earlier]), [earlier, later])
    }

    func testDelay() {
        XCTAssertEqual(LiveTranscript.delay(seconds: 344.4, coveredUntil: 341.3), 3)
        XCTAssertEqual(LiveTranscript.delay(seconds: 300, coveredUntil: 341.3), 0)
    }
}

final class TranscriptSearchTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    let segments = [
        Segment(speaker: "others", start: 2148, end: 2160, text: "Lo que no tenemos cerrado es el alojamiento."),
        Segment(
            speaker: "me", start: 2170, end: 2180,
            text: "¿Quién asume esa comisión de ALOJAMIENTO? El alojamiento importa."),
        Segment(speaker: "others", start: 2191, end: 2200, text: "Lo vemos con cumplimiento."),
    ]

    func testSpeakerFilter() {
        XCTAssertEqual(LiveTranscript.filter(segments, speaker: .all).count, 3)
        XCTAssertEqual(LiveTranscript.filter(segments, speaker: .me).map(\.start), [2170])
        XCTAssertEqual(LiveTranscript.filter(segments, speaker: .others).map(\.start), [2148, 2191])
        XCTAssertEqual(SpeakerFilter.allCases.map(\.title), ["Todos", "Yo", "Otros"])
    }

    func testMatchesIgnoreCaseAndAccents() {
        let matches = LiveTranscript.matches(segments, query: " alojamiento ")
        XCTAssertEqual(matches.map(\.segment), [0, 1, 1])
        XCTAssertEqual(String(segments[1].text[matches[1].range]), "ALOJAMIENTO")
        XCTAssertEqual(LiveTranscript.matches(segments, query: "comision").count, 1)
        XCTAssertTrue(LiveTranscript.matches(segments, query: "   ").isEmpty)
    }

    func testCount() {
        XCTAssertEqual(LiveTranscript.count(active: 1, total: 3), "2 de 3")
        XCTAssertEqual(LiveTranscript.count(active: 7, total: 3), "3 de 3")
        XCTAssertEqual(LiveTranscript.count(active: 0, total: 0), "0")
    }

    func testTranscriptTabOnlyWhileRecordingAndWithSwitch() {
        XCTAssertEqual(
            Tabs.visible(recording: true, hasAnswers: false, hasSummary: false, transcript: true),
            [.notes, .live, .transcript])
        XCTAssertEqual(Tabs.visible(recording: true, hasAnswers: false, hasSummary: false), [.notes, .live])
        XCTAssertEqual(
            Tabs.visible(recording: false, hasAnswers: true, hasSummary: true, transcript: true),
            [.notes, .live, .after])
        XCTAssertEqual(NotesTab.transcript.title, "Transcripción")
        XCTAssertEqual(Tabs.correct(.transcript, visible: [.notes, .live]), .notes)
    }
}
