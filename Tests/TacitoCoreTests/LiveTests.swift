import XCTest

@testable import TacitoCore

final class LiveTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    func testArguments() {
        XCTAssertEqual(Live.arguments(folder: "/c", mode: .summary), ["live", "/c", "--mode", "summary"])
        XCTAssertNil(Live.input(mode: .summary, question: "x"))
        XCTAssertEqual(Live.arguments(folder: "/c", mode: .free), ["live", "/c", "--mode", "free", "--question", "-"])
        XCTAssertEqual(Live.input(mode: .free, question: "¿Y el alojamiento?"), Data("¿Y el alojamiento?".utf8))
    }

    func testParsesAnswerFromContract() {
        let line =
            #"{"ok":true,"mode":"summary","question":null,"answer":"- Uno\n- Dos","at_s":1234.5,"time":"17:42","covered_until":1230.0,"seconds":11.2}"#
        let expected = LiveAnswer(
            mode: "summary", answer: "- Uno\n- Dos", atSeconds: 1234.5, time: "17:42",
            coveredUntil: 1230, seconds: 11.2)
        XCTAssertEqual(
            PipelineCommand.parse(LiveAnswer.self, output: "stray line\n" + line + "\n", code: 0), .success(expected))
        XCTAssertEqual(expected.title, "¿Qué llevamos?")
        XCTAssertEqual(expected.meta, "17:42 · hasta 20:30 · en 11 s")
    }

    func testParsesErrors() {
        func parse(_ output: String, _ code: Int32) -> Result<LiveAnswer, CommandFailure> {
            PipelineCommand.parse(LiveAnswer.self, output: output, code: code)
        }
        XCTAssertEqual(parse(#"{"ok":false,"error":"no audio"}"#, 1), .failure(CommandFailure("no audio")))
        XCTAssertEqual(parse("", 1), .failure(CommandFailure("el pipeline terminó con código 1 sin responder")))
        XCTAssertEqual(parse("Traceback: boom", 1), .failure(CommandFailure("código 1: Traceback: boom")))
        XCTAssertEqual(parse("", 0), .failure(CommandFailure("el pipeline terminó con código 0 sin responder")))
        if case .success = parse(#"{"ok":true,"mode":"summary"}"#, 0) { XCTFail() }
    }

    func testReadsJSONLAnswersNewestFirstAndSkipsBrokenLines() {
        let jsonl = """
            {"ok":true,"mode":"minute","question":null,"answer":"a","at_s":60,"time":"10:01"}
            {"ok":true,"mode":"free","question":"¿Quién paga?","answer":"b","at_s":120}
            {"ok":true,"mode":"summ
            """
        let answers = Live.readAnswers(Data(jsonl.utf8))
        XCTAssertEqual(answers.map(\.answer), ["b", "a"])
        XCTAssertEqual(answers[0].title, "«¿Quién paga?»")
        XCTAssertEqual(answers[1].title, "Último minuto")
        XCTAssertEqual(Live.readAnswers(Data()), [])
    }

    func testLiveAnswersFileWithMixedLines() {
        let jsonl = """
            {"ok":true,"modo":"minuto","pregunta":null,"respuesta":"a","minuto":60,"hora":"10:01","cubre_hasta":58,"segundos":3}
            {"ok":true,"mode":"free","question":"¿Quién paga?","answer":"b","at_s":120}
            {"ok":true,"modo":"libre","pregunta":"¿Y tú?","respuesta":"c","minuto":180}
            """
        let answers = Live.readAnswers(Data(jsonl.utf8))
        XCTAssertEqual(answers.map(\.answer), ["c", "b", "a"])
        XCTAssertEqual(answers.map(\.mode), ["free", "free", "minute"])
        XCTAssertEqual(answers[2].coveredUntil, 58)
        XCTAssertEqual(answers[2].title, "Último minuto")
    }

    func testLiveModesAreTheCommandLineNames() {
        XCTAssertEqual(LiveMode.allCases.map(\.rawValue), ["summary", "minute", "five", "questions", "free"])
    }

    func testQuoteWithMinuteInGrayBlock() {
        let answer = LiveAnswer(
            mode: "summary", answer: "- El piloto arranca el 12 de enero\n\n  - 20 asesores\n", atSeconds: 1625)
        XCTAssertEqual(
            Live.quote(answer), "> **¿Qué llevamos?** · 27:05\n> - El piloto arranca el 12 de enero\n> - 20 asesores")
        let noMinute = LiveAnswer(mode: "free", question: "¿Y?", answer: "Nada")
        XCTAssertEqual(Live.quote(noMinute), "> **«¿Y?»**\n> Nada")
    }

    func testInsertionDoesNotTouchWrittenText() {
        let quote = "> **X**"
        XCTAssertEqual(Live.insertion(quote: quote, after: ""), "> **X**\n")
        XCTAssertEqual(Live.insertion(quote: quote, after: "hola"), "\n\n> **X**\n")
        XCTAssertEqual(Live.insertion(quote: quote, after: "hola\n"), "\n> **X**\n")
        XCTAssertEqual(Live.insertion(quote: quote, after: "hola\n\n"), "> **X**\n")
        for written in ["", "hola", "hola\n", "- a\n\n"] {
            let updated = written + Live.insertion(quote: quote, after: written)
            XCTAssertTrue(updated.hasPrefix(written))
        }
    }

    func testAnswerAndSummaryLines() {
        let markdown =
            "## Decisiones\n- Uno **clave**\n  - sub\n**Tareas**\nPreguntas abiertas:\nTexto suelto. Con punto.\n\n* Otra"
        XCTAssertEqual(
            Live.lines(markdown),
            [
                .group("Decisiones"), .bullet("Uno clave", level: 0), .bullet("sub", level: 1), .group("Tareas"),
                .group("Preguntas abiertas"), .paragraph("Texto suelto. Con punto."), .bullet("Otra", level: 0),
            ])
        XCTAssertEqual(Live.lines("**Ojo** con esto **ya**"), [.paragraph("Ojo con esto ya")])
    }

    func testDiscardRemovesLiveTranscription() {
        XCTAssertEqual(
            Notes.cleanup(files: ["meta.json", "yo.wav", "otros.wav", "vivo"], hasNotes: false), .deleteFolder)
        XCTAssertEqual(
            Notes.cleanup(files: ["meta.json", "yo.wav", "otros.wav", "vivo", "notas.md"], hasNotes: true),
            .removeMedia(["yo.wav", "otros.wav", "vivo"]))
    }

    func testDiscardWithCalendarBriefDeletesRecording() {
        XCTAssertEqual(
            Notes.cleanup(files: ["meta.json", "yo.wav", "otros.wav", "vivo", "brief.json"], hasNotes: false),
            .deleteFolder)
        XCTAssertEqual(
            Notes.cleanup(files: ["meta.json", "yo.wav", "otros.wav", "brief.json.tmp"], hasNotes: false),
            .deleteFolder)
        XCTAssertEqual(
            Notes.cleanup(files: ["meta.json", "yo.wav", "otros.wav", "brief.json", "notas.md"], hasNotes: true),
            .removeMedia(["yo.wav", "otros.wav"]))
    }

    func testFreeMemory() {
        let output =
            "The system has 34359738368 (8388608 pages with a page size of 4096).\n...\nSystem-wide memory free percentage: 63%\n"
        XCTAssertEqual(Live.freeMemory(output), 63)
        XCTAssertNil(Live.freeMemory("nada"))
    }

    func testLiveConfigDefaultAndNested() throws {
        XCTAssertTrue(Config.default.live.backgroundTranscription)
        let disabled = try JSONDecoder().decode(
            Config.self, from: Data(#"{"live":{"background_transcription":false}}"#.utf8))
        XCTAssertFalse(disabled.live.backgroundTranscription)
        let empty = try JSONDecoder().decode(Config.self, from: Data(#"{"live":{}}"#.utf8))
        XCTAssertTrue(empty.live.backgroundTranscription)
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Config.default)) as? [String: Any]
        XCTAssertEqual((encoded?["live"] as? [String: Any])?["background_transcription"] as? Bool, true)
    }
}
