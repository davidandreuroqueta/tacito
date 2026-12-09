import XCTest

@testable import TacitoCore

final class PeopleTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    func testSamePersonByNameAndEmail() {
        XCTAssertTrue(People.isSame("ana.perez@example.com", "Pérez Ana"))
        XCTAssertTrue(People.isSame("Ana Pérez", "Pérez Ana (Dirección de Producto)"))
        XCTAssertTrue(People.isSame("ANA PEREZ", "ana perez"))
        XCTAssertFalse(People.isSame("Ana Pérez", "Ana Ruiz"))
        XCTAssertFalse(People.isSame("Adm_ROOT", "Bob Chen"))
        XCTAssertTrue(People.isMe("Sam Taylor", me: "Sam"))
        XCTAssertFalse(People.isMe("Ana Sam", me: "Sam"))
        XCTAssertEqual(People.initials("Alice Martin (Globex)"), "AM")
        XCTAssertEqual(People.initials("bob@example.com"), "B")
    }

    func testSelectsFromIndexInviteesAndVoices() {
        let index = [
            IndexParticipation(
                date: "2026-12-01 10:00",
                participants: ["Alice Martin", "Sam Taylor", "alice.martin@globex.example", "Bob Chen"]),
            IndexParticipation(date: "2026-11-20 10:00", participants: ["Martin Alice (Producto)", "Dan Novak"]),
            IndexParticipation(date: "2026-11-18 10:00", participants: ["Alice Martin", " ", "1234"]),
        ]
        let people = People.select(
            index: index, invited: ["Carol Diaz", "bob.chen@acme.example"],
            known: ["Dan Novak", "Eve Lopez"], me: "Sam")
        XCTAssertEqual(people.map(\.name), ["Bob Chen", "Carol Diaz", "Alice Martin", "Dan Novak", "Eve Lopez"])
        let alice = people.first { $0.name == "Alice Martin" }
        XCTAssertEqual(alice?.meetings, 3)
        XCTAssertEqual(alice?.email, "alice.martin@globex.example")
        XCTAssertEqual(alice?.last, "2026-12-01 10:00")
        XCTAssertEqual(people.first { $0.name == "Bob Chen" }?.invitedToday, true)
        XCTAssertEqual(people.first { $0.name == "Dan Novak" }?.knownVoice, true)
        XCTAssertEqual(people.first { $0.name == "Eve Lopez" }?.meetings, 0)
        XCTAssertFalse(people.contains { $0.name.hasPrefix("Sam") })
    }

    func testFilterIgnoresAccentsAndCase() {
        let people = People.select(
            index: [IndexParticipation(date: "f", participants: ["Íñigo Peña", "Ana Ruiz"])],
            invited: [], known: [], me: "Sam")
        XCTAssertEqual(People.filter(people, "inigo pen").map(\.name), ["Íñigo Peña"])
        XCTAssertEqual(People.filter(people, "").count, 2)
        XCTAssertEqual(People.filter(people, "zz"), [])
    }

    func testKnownVoicesFromLibrary() {
        let library = Data(
            #"{"version": 1, "personas": {"Ana": [{"huella": [0.1]}, {"huella": [0.2]}], "Vacía": []}}"#.utf8)
        XCTAssertEqual(People.knownVoices(library), ["Ana": 2])
        let current = Data(
            #"{"version": 1, "people": {"Ana": [{"embedding": [0.1]}, {"embedding": [0.2]}], "Empty": []}}"#.utf8)
        XCTAssertEqual(People.knownVoices(current), ["Ana": 2])
        XCTAssertEqual(People.knownVoices(Data("[]".utf8)), [:])
    }

    func testMCPRequestAndResponse() throws {
        let request = People.mcpRequest(name: "Ana \"la\" Pérez")
        let lines = request.split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        let call = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any])
        let params = try XCTUnwrap(call["params"] as? [String: Any])
        XCTAssertEqual(params["name"] as? String, "person")
        XCTAssertEqual((params["arguments"] as? [String: String])?["name"], "Ana \"la\" Pérez")

        let profile =
            #"{"name": "Ana", "seen_as": ["Ana Pérez"], "total_meetings": 2, "last": "2026-12-01T16:31:43+01:00", "first": "2026-11-24T17:02:52+01:00", "meetings": [{"folder": "/m/a", "date": "2026-12-01T16:31:43+01:00", "title": "A"}], "open_tasks": [{"text": "Enviar", "owner": null, "date": "2026-11-25", "title": "A", "folder": "/m/a"}]}"#
        let text = String(decoding: try JSONEncoder().encode(profile), as: UTF8.self)
        let output =
            #"{"jsonrpc": "2.0", "id": 1, "result": {}}"# + "\n"
            + #"{"jsonrpc": "2.0", "id": 2, "result": {"content": [{"type": "text", "text": "# + text
            + #"}], "isError": false}}"#
        let parsed = try People.parseMCP(output).get()
        XCTAssertEqual(parsed.totalMeetings, 2)
        XCTAssertEqual(parsed.meetings.first?.title, "A")
        XCTAssertEqual(parsed.openTasks.first?.text, "Enviar")

        let failure =
            #"{"jsonrpc": "2.0", "id": 2, "result": {"content": [{"type": "text", "text": "{\"error\": \"falta nombre\"}"}], "isError": true}}"#
        XCTAssertEqual(People.parseMCP(failure), .failure(CommandFailure("falta nombre")))
        XCTAssertEqual(
            People.parseMCP(#"{"jsonrpc": "2.0", "id": 2, "error": {"code": -32602, "message": "x"}}"#),
            .failure(CommandFailure("x")))
        XCTAssertEqual(People.parseMCP(""), .failure(CommandFailure("el MCP no respondió")))
    }

    func testProfileTaskAndVoiceLookup() throws {
        let summary = try XCTUnwrap(After.read(Data(AfterTests.summary.utf8)))
        XCTAssertEqual(People.task(" Enviar el plan", in: summary)?.id, 1)
        XCTAssertNil(People.task("Otra", in: summary))
        XCTAssertNil(People.task("Enviar el plan", in: nil))
        let voices = [Voice(id: "Persona 1", track: "otros", name: "Pérez Ana", seconds: 30, sample: [1, 6])]
        XCTAssertEqual(People.voice("ana.perez@example.com", in: voices)?.id, "Persona 1")
        XCTAssertNil(People.voice("Bob", in: voices))
    }
}
