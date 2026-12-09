import XCTest

@testable import TacitoCore

final class LivePanelTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    static let panelOutput =
        #"{"ok": true, "mode": "panel", "decisions": [{"text": "Mismo diseño en todos", "at_s": 57}], "tasks": [{"text": "Enviar la lista de pantallas", "owner": "Enrique", "at_s": 27}, {"text": "Revisar el legal", "owner": null, "at_s": null}], "questions": [{"text": "¿Quién paga el alojamiento?", "at_s": 260}], "covered_until": 341.3, "new": true, "at_s": 341.3, "new_mentions": [{"at_s": 319.09, "text": "Igualmente, Sam.", "reason": "name"}], "seconds": 13.2}"#

    func testPanelOutput() throws {
        let panel = try PipelineCommand.parse(LivePanel.self, output: Self.panelOutput, code: 0).get()
        XCTAssertEqual(panel.decisions, [PanelItem(text: "Mismo diseño en todos", atSeconds: 57)])
        XCTAssertEqual(panel.tasks[0].line, "Enrique: Enviar la lista de pantallas")
        XCTAssertEqual(panel.tasks[1].line, "Revisar el legal")
        XCTAssertNil(panel.tasks[1].atSeconds)
        XCTAssertEqual(panel.items(.questions).count, 1)
        XCTAssertEqual(panel.coveredUntil, 341.3)
        XCTAssertTrue(panel.isNew)
        XCTAssertEqual(panel.mentions, [Mention(atSeconds: 319.09, text: "Igualmente, Sam.", reason: "name")])
        XCTAssertFalse(panel.isEmpty)
    }

    func testLivePanelDecodesLegacyFile() throws {
        let data = Data(
            #"{"decisiones": [{"texto": "A", "minuto": 3}], "tareas": [{"texto": "B", "responsable": "Sam", "minuto": 4}], "preguntas": [], "cubre_hasta": 90.0}"#
                .utf8)
        let panel = try XCTUnwrap(LivePanel.read(data))
        XCTAssertEqual(panel.decisions, [PanelItem(text: "A", atSeconds: 3)])
        XCTAssertEqual(panel.tasks, [PanelItem(text: "B", atSeconds: 4, owner: "Sam")])
        XCTAssertEqual(panel.coveredUntil, 90)
    }

    func testPanelSavedOnDisk() throws {
        let data = Data(
            #"{"decisions": [], "tasks": [], "questions": [{"text": "¿Fecha?", "at_s": 12}], "covered_until": 90.0}"#
                .utf8)
        let panel = try XCTUnwrap(LivePanel.read(data))
        XCTAssertEqual(panel.questions.count, 1)
        XCTAssertTrue(panel.isNew)
        XCTAssertTrue(panel.mentions.isEmpty)
        XCTAssertTrue(LivePanel().isEmpty)
    }

    func testNoNewsDoesNotRepaintAndAnErrorDoesNotClear() {
        let previous = LivePanel(decisions: [PanelItem(text: "A")], coveredUntil: 100)
        let same = LivePanel(
            decisions: [PanelItem(text: "A")], coveredUntil: 100, isNew: false,
            mentions: [Mention(atSeconds: 1, text: "Sam", reason: "name")])
        let other = LivePanel(decisions: [PanelItem(text: "B")], coveredUntil: 200)
        XCTAssertEqual(LivePanel.next(previous: previous, result: .success(same)), previous)
        XCTAssertEqual(LivePanel.next(previous: previous, result: .failure(CommandFailure("haiku"))), previous)
        XCTAssertEqual(LivePanel.next(previous: previous, result: .success(other)), other)
        XCTAssertEqual(LivePanel.next(previous: nil, result: .success(same)), same)
        XCTAssertNil(LivePanel.next(previous: nil, result: .failure(CommandFailure("x"))))
    }

    func testQuoteOfAnItem() {
        XCTAssertEqual(
            LivePanel.quote(PanelItem(text: "Enviar\nlista", atSeconds: 760, owner: "Sam"), group: .tasks),
            "> **Tarea** · 12:40\n> Sam: Enviar lista")
        XCTAssertEqual(
            LivePanel.quote(PanelItem(text: "¿Quién paga?"), group: .questions), "> **Pregunta**\n> ¿Quién paga?")
        XCTAssertEqual(PanelGroup.allCases.map(\.title), ["Decisiones", "Tareas", "Preguntas"])
    }
}
