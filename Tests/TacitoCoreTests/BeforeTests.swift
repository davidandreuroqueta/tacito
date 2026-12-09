import XCTest

@testable import TacitoCore

final class BeforeTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    let madrid = TimeZone(identifier: "Europe/Madrid")!

    func testBeforeTabOnlyWhileRecordingWithEvent() {
        XCTAssertEqual(
            Tabs.visible(recording: true, hasAnswers: false, hasSummary: false, withEvent: true),
            [.before, .notes, .live])
        XCTAssertEqual(
            Tabs.visible(recording: false, hasAnswers: false, hasSummary: true, withEvent: true),
            [.notes, .after])
        XCTAssertEqual(
            Tabs.visible(recording: true, hasAnswers: false, hasSummary: false, withEvent: false),
            [.notes, .live])
        XCTAssertEqual(Tabs.correct(.before, visible: [.notes, .after]), .notes)
        XCTAssertEqual(NotesTab.before.title, "Antes")
    }

    func testBriefArguments() {
        let start = Date(timeIntervalSince1970: 1_796_202_000)
        let event = BriefEvent(
            title: String(repeating: "x", count: 400), start: start, end: start.addingTimeInterval(3600),
            participants: ["Pérez, Ana", " ", "ana@example.com"])
        let arguments = Before.arguments(event, folder: "/c", timeZone: madrid)
        XCTAssertEqual(Array(arguments[0...1]), ["brief", "event"])
        XCTAssertEqual(arguments[3].count, 300)
        XCTAssertEqual(
            arguments[4...],
            [
                "--start", "2026-12-02T10:00:00+01:00", "--end", "2026-12-02T11:00:00+01:00",
                "--participants", "Pérez  Ana,ana@example.com", "--folder", "/c",
            ])
        let minimal = Before.arguments(
            BriefEvent(title: "T", start: start, end: nil, participants: []), folder: nil, timeZone: madrid)
        XCTAssertEqual(minimal, ["brief", "event", "--title", "T", "--start", "2026-12-02T10:00:00+01:00"])
    }

    func testParsesBriefContract() throws {
        let output =
            #"{"ok": true, "brief_md": "**Con quién:** Ana", "goals": ["Cerrar el alcance", {"text": "Fecha piloto", "covered": true}], "ai": true, "previous": [{"folder": "/m/2026-12-01_1716_X", "date": "2026-12-01T17:16:35+01:00", "title": "X"}], "open_tasks": [{"text": "Enviar el plan", "date": "2026-11-27", "title": "X", "folder": "/m"}]}"#
        let brief = try Before.parse(output: "log\n" + output, code: 0).get()
        XCTAssertEqual(brief.goals, [Goal(text: "Cerrar el alcance"), Goal(text: "Fecha piloto", covered: true)])
        XCTAssertEqual(brief.previous.first?.title, "X")
        XCTAssertEqual(brief.openTasks.first?.owner, nil)
        XCTAssertTrue(brief.ai)
        XCTAssertEqual(
            Before.parse(output: #"{"ok": false, "error": "--folder is not a folder"}"#, code: 1),
            .failure(CommandFailure("--folder is not a folder")))
        XCTAssertEqual(
            Before.parse(output: "", code: 1),
            .failure(CommandFailure("el pipeline terminó con código 1 sin responder")))
    }

    func testBriefDecodesLegacyAndNew() throws {
        let legacy = Data(
            #"{"ok": true, "brief_md": "x", "objetivos": ["Cerrar", {"texto": "Fecha", "tratado": true}], "ia": true, "previas": [{"carpeta": "/m", "fecha": "2026-12-01", "titulo": "X"}], "tareas_abiertas": [{"texto": "Enviar", "responsable": "Ana", "fecha": "2026-11-27", "titulo": "X", "carpeta": "/m"}], "aviso": "w"}"#
                .utf8)
        let new = Data(
            #"{"ok": true, "brief_md": "x", "goals": ["Cerrar", {"text": "Fecha", "covered": true}], "ai": true, "previous": [{"folder": "/m", "date": "2026-12-01", "title": "X"}], "open_tasks": [{"text": "Enviar", "owner": "Ana", "date": "2026-11-27", "title": "X", "folder": "/m"}], "warning": "w"}"#
                .utf8)
        let brief = try XCTUnwrap(Before.read(new))
        XCTAssertEqual(Before.read(legacy), brief)
        XCTAssertEqual(brief.goals, [Goal(text: "Cerrar"), Goal(text: "Fecha", covered: true)])
        XCTAssertEqual(brief.openTasks.first?.owner, "Ana")
        XCTAssertEqual(brief.warning, "w")
    }

    func testSavingGoalsOnLegacyBriefWritesCurrentKeys() throws {
        let original = Data(#"{"ok":true,"brief_md":"hola","objetivos":["a"],"ia":true}"#.utf8)
        let updated = try XCTUnwrap(Before.withGoals(original, goals: [Goal(text: "a", covered: true)]))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: updated) as? [String: Any])
        XCTAssertNil(object["objetivos"])
        XCTAssertNil(object["ia"])
        XCTAssertEqual(object["ai"] as? Bool, true)
    }

    func testSavingGoalsKeepsRestOfBrief() throws {
        let original = Data(#"{"ok":true,"brief_md":"hola","goals":["a"],"previous":[]}"#.utf8)
        let updated = try XCTUnwrap(
            Before.withGoals(
                original,
                goals: [
                    Goal(text: " a ", covered: true),
                    Goal(text: "  "), Goal(text: "b"),
                ]))
        let brief = try XCTUnwrap(Before.read(updated))
        XCTAssertEqual(brief.briefMd, "hola")
        XCTAssertEqual(brief.goals, [Goal(text: "a", covered: true), Goal(text: "b")])
        XCTAssertNotNil(Before.withGoals(nil, goals: []))
        XCTAssertNil(Before.read(Data(repeating: 0x20, count: 1_000_001)))
    }

    func testRemainingTimeAndTwoThirdsMoment() throws {
        let start = Date(timeIntervalSince1970: 0)
        let timing = try XCTUnwrap(EventTiming(start: start, end: start.addingTimeInterval(3600)))
        XCTAssertEqual(timing.noticeMoment, start.addingTimeInterval(2400))
        XCTAssertEqual(timing.remainingText(start.addingTimeInterval(2400)), "Quedan 20 min")
        XCTAssertEqual(timing.remainingText(start.addingTimeInterval(2401)), "Quedan 20 min")
        XCTAssertEqual(timing.remainingText(start.addingTimeInterval(3570)), "Queda menos de 1 min")
        XCTAssertEqual(timing.remainingText(start.addingTimeInterval(4000)), "Tiempo cumplido")
        XCTAssertEqual(timing.progress(start.addingTimeInterval(-10)), 0)
        XCTAssertEqual(timing.progress(start.addingTimeInterval(1800)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(timing.progress(start.addingTimeInterval(9000)), 1)
        XCTAssertNil(EventTiming(start: start, end: start))
    }

    func testSingleNoticeAtTwoThirds() throws {
        let start = Date(timeIntervalSince1970: 0)
        let timing = try XCTUnwrap(EventTiming(start: start, end: start.addingTimeInterval(3600)))
        var notice = TwoThirdsNotice()
        notice.review(now: start.addingTimeInterval(2399), timing: timing, pending: 2)
        XCTAssertFalse(notice.visible)
        notice.review(now: start.addingTimeInterval(2400), timing: timing, pending: 2)
        XCTAssertTrue(notice.visible)
        notice.close()
        notice.review(now: start.addingTimeInterval(2500), timing: timing, pending: 2)
        XCTAssertFalse(notice.visible)

        var laterNotice = TwoThirdsNotice()
        laterNotice.review(now: start.addingTimeInterval(2500), timing: timing, pending: 0)
        XCTAssertFalse(laterNotice.visible)
        laterNotice.review(now: start.addingTimeInterval(2600), timing: timing, pending: 1)
        XCTAssertTrue(laterNotice.visible)
        laterNotice.review(now: start.addingTimeInterval(2700), timing: timing, pending: 0)
        XCTAssertFalse(laterNotice.visible)
        laterNotice.review(now: start.addingTimeInterval(2800), timing: timing, pending: 1)
        XCTAssertFalse(laterNotice.visible)

        var late = TwoThirdsNotice()
        late.review(now: start.addingTimeInterval(3700), timing: timing, pending: 1)
        XCTAssertFalse(late.visible)
        var noEvent = TwoThirdsNotice()
        noEvent.review(now: start.addingTimeInterval(2500), timing: nil, pending: 1)
        XCTAssertFalse(noEvent.visible)
    }

    func testTodayAgenda() throws {
        let now = Date(timeIntervalSince1970: 1_796_198_100)
        let event = { (title: String, hours: Double) in
            DayEvent(
                title: title, start: now.addingTimeInterval(hours * 3600),
                end: now.addingTimeInterval(hours * 3600 + 1800),
                participants: ["Ana Pérez", "ana@example.com"])
        }
        let agenda = Agenda.build(
            [event("Tarde", 6), event("Comité", 1), event("Mañana", 20)], now: now, timeZone: madrid)
        XCTAssertEqual(agenda.date, "2026-12-02")
        XCTAssertEqual(agenda.generatedAt, "2026-12-02T08:55:00+01:00")
        XCTAssertEqual(agenda.events.map(\.title), ["Comité", "Tarde"])
        XCTAssertEqual(agenda.events[0].start, "2026-12-02T09:55:00+01:00")
        let data = try XCTUnwrap(Agenda.data(agenda))
        XCTAssertEqual(try JSONDecoder().decode(TodayAgenda.self, from: data), agenda)
        let many = (0..<80).map { index in event("E\(index)", Double(index) / 100) }
        XCTAssertEqual(Agenda.build(many, now: now, timeZone: madrid).events.count, 50)
        XCTAssertTrue(Agenda.isDue(lastDay: nil, now: now, timeZone: madrid))
        XCTAssertTrue(Agenda.isDue(lastDay: "2026-12-01", now: now, timeZone: madrid))
        XCTAssertFalse(Agenda.isDue(lastDay: "2026-12-02", now: now, timeZone: madrid))
    }

    func testAttendeeFromMailto() {
        XCTAssertEqual(Attendee.email(fromURL: "mailto:ana.perez@example.com"), "ana.perez@example.com")
        XCTAssertEqual(Attendee.email(fromURL: "MAILTO:ana%2Bq@example.com?subject=a"), "ana+q@example.com")
        XCTAssertNil(Attendee.email(fromURL: "https://example.com"))
        XCTAssertNil(Attendee.email(fromURL: "mailto:nada"))
        XCTAssertEqual(
            Attendee.from(name: "Ana Pérez", url: "mailto:ana@example.com"),
            Attendee(name: "Ana Pérez", email: "ana@example.com"))
        XCTAssertEqual(
            Attendee.from(name: nil, url: "mailto:ana@example.com"),
            Attendee(name: "ana@example.com", email: "ana@example.com"))
        XCTAssertEqual(Attendee.from(name: "Sala 3", url: "urn:x"), Attendee(name: "Sala 3", email: nil))
        XCTAssertNil(Attendee.from(name: " ", url: "urn:x"))
    }
}
