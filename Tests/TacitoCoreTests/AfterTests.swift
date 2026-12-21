import XCTest

@testable import TacitoCore

final class AfterTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    static let summary = #"""
        {"template": "client",
         "sections": [{"title": "Acuerdos", "points": [{"text": "12 pantallas", "author": "notes", "at_s": 754},
                                                       {"text": "Sale el monetario", "author": "ai", "at_s": null},
                                                       {"text": "Raro", "author": "otro"}]}],
         "tasks": [{"id": 1, "text": "Enviar el plan", "owner": "Dan", "due": "2026-12-05", "at_s": 812,
                    "done": false, "links": {}},
                   {"id": 2, "text": "Revisar texto legal", "owner": null, "due": null, "at_s": null,
                    "done": false, "links": {"linear": {"ref": "ACME-12", "url": "https://linear.app/x/issue/ACME-12"}}},
                   {"id": 3, "text": "Confirmar TER", "done": true}],
         "untouched_goals": ["Quién paga el alojamiento"]}
        """#

    static let legacySummary = #"""
        {"plantilla": "cliente",
         "secciones": [{"titulo": "Acuerdos", "puntos": [{"texto": "12 pantallas", "autor": "notas", "minuto": 754},
                                                         {"texto": "Sale el monetario", "autor": "ia", "minuto": null},
                                                         {"texto": "Raro", "autor": "otro"}]}],
         "tareas": [{"id": 1, "texto": "Enviar el plan", "responsable": "Dan", "fecha": "2026-12-05", "minuto": 812,
                     "hecha": false, "linear": null, "linear_url": null},
                    {"id": 2, "texto": "Revisar texto legal", "responsable": null, "fecha": null, "minuto": null,
                     "hecha": false, "linear": "ACME-12", "linear_url": "https://linear.app/x/issue/ACME-12"},
                    {"id": 3, "texto": "Confirmar TER", "hecha": true}],
         "objetivos_sin_tocar": ["Quién paga el alojamiento"]}
        """#

    func testReadsSummaryJSONContract() throws {
        let summary = try XCTUnwrap(After.read(Data(Self.summary.utf8)))
        XCTAssertEqual(summary.template, "client")
        XCTAssertEqual(summary.sections[0].points.map(\.author), [.notes, .ai, .ai])
        XCTAssertEqual(summary.sections[0].points[0].atSeconds, 754)
        XCTAssertNil(summary.sections[0].points[1].atSeconds)
        XCTAssertEqual(summary.tasks.map(\.id), [1, 2, 3])
        XCTAssertEqual(summary.openCount, 2)
        XCTAssertEqual(summary.pendingIds(for: "linear"), [1])
        XCTAssertEqual(summary.tasks[1].links["linear"]?.link?.absoluteString, "https://linear.app/x/issue/ACME-12")
        XCTAssertNil(summary.tasks[0].links["linear"])
        XCTAssertEqual(summary.untouchedGoals, ["Quién paga el alojamiento"])
    }

    func testSummaryDecodesNewSample() throws {
        let summary = try XCTUnwrap(After.read(Data(Self.summary.utf8)))
        XCTAssertEqual(summary.sections[0].title, "Acuerdos")
        XCTAssertEqual(
            summary.tasks[0],
            MeetingTask(id: 1, text: "Enviar el plan", owner: "Dan", due: "2026-12-05", atSeconds: 812))
    }

    func testSummaryDecodesLegacySample() throws {
        let legacy = try XCTUnwrap(After.read(Data(Self.legacySummary.utf8)))
        XCTAssertEqual(legacy, try XCTUnwrap(After.read(Data(Self.summary.utf8))))
        let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ContractSamples")
        let old = try XCTUnwrap(After.read(Data(contentsOf: samples.appendingPathComponent("legacy-v2/summary.json"))))
        let new = try XCTUnwrap(After.read(Data(contentsOf: samples.appendingPathComponent("summary.json"))))
        XCTAssertEqual(old.template, "client")
        XCTAssertEqual(old.tasks, new.tasks)
        XCTAssertEqual(old.sections.map(\.points), new.sections.map(\.points))
    }

    func testLegacyLinearBecomesLink() throws {
        let summary = try XCTUnwrap(After.read(Data(Self.legacySummary.utf8)))
        XCTAssertEqual(
            summary.tasks[1].links["linear"], TaskLink(ref: "ACME-12", url: "https://linear.app/x/issue/ACME-12"))
        XCTAssertTrue(summary.tasks[0].links.isEmpty)
    }

    func testBrokenOrOversizedSummary() {
        XCTAssertNil(After.read(Data("{\"sections\": [".utf8)))
        XCTAssertNil(After.read(Data(#"{"tasks": [{"text": "sin id"}]}"#.utf8)))
        XCTAssertNil(After.read(Data(#"{"tareas": [{"texto": "sin id"}]}"#.utf8)))
        XCTAssertEqual(After.read(Data("{}".utf8)), MeetingSummary(sections: []))
        XCTAssertNil(After.read(Data(repeating: 0x20, count: 1_000_001)))
    }

    func testAudioStartsFiveSecondsBeforeMinute() {
        XCTAssertEqual(After.audioStart(at: 754), 749)
        XCTAssertEqual(After.audioStart(at: 3), 0)
        XCTAssertEqual(After.audio(files: ["yo.m4a", "otros.m4a", "meta.json"]), "otros.m4a")
        XCTAssertEqual(After.audio(files: ["otros.wav"]), "otros.wav")
        XCTAssertNil(After.audio(files: ["yo.m4a"]))
    }

    func testTextsOfTheChosenTasks() throws {
        let summary = try XCTUnwrap(After.read(Data(Self.summary.utf8)))
        XCTAssertEqual(summary.texts(of: [3, 1, 9]), ["Enviar el plan", "Confirmar TER"])
    }

    func testArguments() {
        XCTAssertEqual(
            After.taskArguments(folder: "/c", id: 2, text: "Send it", done: true),
            ["task", "/c", "2", "--done", "true", "--text", "Send it"])
        XCTAssertEqual(After.emailArguments(folder: "/c"), ["email", "/c"])
    }

    func testParsesPipelineResponses() throws {
        let response = try PipelineCommand.parse(
            TaskResponse.self, output: #"{"ok": true, "task": {"id": 1, "text": "a", "done": true, "links": {}}}"#,
            code: 0
        ).get()
        XCTAssertTrue(response.task.done)
        let draft = try PipelineCommand.parse(
            EmailDraft.self, output: #"{"ok": true, "subject": "Comité", "body": "Hola", "to": ["ana@example.com"]}"#,
            code: 0
        ).get()
        XCTAssertEqual(draft, EmailDraft(subject: "Comité", body: "Hola", to: ["ana@example.com"]))
        XCTAssertEqual(
            PipelineCommand.parse(TaskResponse.self, output: #"{"ok": true}"#, code: 0).map { _ in true }.isFailure,
            true)
    }

    func testSavedEmail() {
        let draft = After.readEmail("Asunto: Comité: siguientes pasos\n\nHola Ana:\n\nGracias.\n")
        XCTAssertEqual(draft, EmailDraft(subject: "Comité: siguientes pasos", body: "Hola Ana:\n\nGracias."))
        XCTAssertNil(After.readEmail("Hola"))
        XCTAssertEqual(
            After.readEmail(After.emailText(EmailDraft(subject: "A", body: "B\nC"))),
            EmailDraft(subject: "A", body: "B\nC"))
    }

    func testEmailDraftAcceptsBothSubjectLabels() {
        let english = After.readEmail("Subject: Plan\n\nHola.\n")
        let spanish = After.readEmail("Asunto: Plan\n\nHola.\n")
        XCTAssertEqual(english, EmailDraft(subject: "Plan", body: "Hola."))
        XCTAssertEqual(spanish, english)
        XCTAssertTrue(After.emailText(EmailDraft(subject: "A", body: "B")).hasPrefix("Subject: A"))
    }

    func testRecipientsExcludeTheRecorder() {
        let attendees = [
            Attendee(name: "Sam Taylor", email: "s@acme.example"),
            Attendee(name: "Ana Pérez", email: "ana@example.com"),
            Attendee(name: "Sala 3", email: nil), Attendee(name: "Raro", email: "no es correo"),
        ]
        XCTAssertEqual(After.recipients(attendees, me: "Sam"), ["ana@example.com"])
    }

    func testTaskDate() {
        XCTAssertEqual(After.taskDate("2026-12-05"), "5 dic")
        XCTAssertNil(After.taskDate("2026-13-05"))
        XCTAssertNil(After.taskDate(nil))
        XCTAssertNil(After.taskDate("mañana"))
    }

    func testMailtoEncoding() throws {
        let url = try XCTUnwrap(
            Mailto.url(
                to: ["ana@client.example", "mal correo", "dan+t@acme.example"],
                subject: "Comité: resumen & pasos ¿sí?",
                body: "Hola Ana:\n\n- 12 pantallas = 100%\nUn saludo"))
        XCTAssertEqual(
            url.absoluteString,
            "mailto:ana@client.example,dan%2Bt@acme.example?subject=Comit%C3%A9%3A%20resumen%20%26%20pasos%20%C2%BFs%C3%AD%3F"
                + "&body=Hola%20Ana%3A%0D%0A%0D%0A-%2012%20pantallas%20%3D%20100%25%0D%0AUn%20saludo")
        XCTAssertEqual(Mailto.url(to: [], subject: "", body: "")?.absoluteString, "mailto:")
        XCTAssertEqual(
            Mailto.url(to: ["a@example.com"], subject: "x", body: "")?.absoluteString,
            "mailto:a@example.com?subject=x")
    }

    func testMailtoRejectsInjectedHeaders() throws {
        let url = try XCTUnwrap(Mailto.url(to: ["a@example.com?bcc=x@y.z"], subject: "a&bcc=x@y.z", body: "b"))
        XCTAssertEqual(url.absoluteString, "mailto:?subject=a%26bcc%3Dx%40y.z&body=b")
    }

    func testMailtoWithVariedCharacters() throws {
        let samples = ["#", "%", "&", "=", "?", "+", "/", "😀", "\r\n", "\t", "ñ", "\"", "<>", "\u{0}"]
        for sample in samples {
            let url = try XCTUnwrap(Mailto.url(to: ["a@example.com"], subject: sample, body: sample), sample)
            let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            XCTAssertEqual(components.queryItems?.count, 2, sample)
            XCTAssertEqual(components.queryItems?.first { $0.name == "subject" }?.value, sample, sample)
        }
    }
}

extension Result {
    var isFailure: Bool { if case .failure = self { return true } else { return false } }
}
