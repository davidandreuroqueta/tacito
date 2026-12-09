import XCTest

@testable import TacitoCore

final class VoicesTests: XCTestCase {
    override func setUp() { L10n.language = "es" }
    override func tearDown() { L10n.language = nil }

    let json = """
        {"version": 1, "modelo": "pyannote", "convocados": ["Dan Novak"], "voces": [
         {"id": "Persona 1", "pista": "otros", "etiqueta": "SPEAKER_00", "nombre": "Dan Novak", "origen": "calendario",
          "similitud": null, "segundos": 97.9, "muestra": [734.82, 740.82], "huella": [0.1, 0.2]},
         {"id": "Persona 2", "pista": "otros", "etiqueta": "SPEAKER_01", "nombre": null, "origen": null,
          "similitud": null, "segundos": 26.6, "muestra": [882.56, 883.0], "huella": null}]}
        """

    func testReadsThePipelineFile() throws {
        let file = try XCTUnwrap(Voices.read(Data(json.utf8)))
        XCTAssertEqual(file.invitees, ["Dan Novak"])
        XCTAssertEqual(file.voices.map(\.id), ["Persona 1", "Persona 2"])
        XCTAssertEqual(file.voices[0].name, "Dan Novak")
        XCTAssertNil(file.voices[1].name)
        XCTAssertEqual(Voices.unnamedCount(file.voices), 1)
        XCTAssertEqual(Voices.sourceLabel(file.voices[0]), "Del calendario")
        XCTAssertEqual(Voices.sourceLabel(file.voices[1]), "Sin nombre")
        XCTAssertEqual(Voices.duration(file.voices[0].seconds), "1 min 38 s")
        XCTAssertEqual(Voices.duration(26.6), "27 s")
    }

    func testVoicesFileDecodesLegacyAndNew() throws {
        let currentJSON = """
            {"version": 1, "model": "pyannote", "invitees": ["Dan Novak"], "voices": [
             {"id": "Speaker 1", "track": "others", "label": "SPEAKER_00", "name": "Dan Novak", "source": "calendar",
              "similarity": null, "seconds": 97.9, "sample": [734.82, 740.82], "embedding": [0.1, 0.2]},
             {"id": "Speaker 2", "track": "room", "label": "SPEAKER_01", "name": null, "source": null,
              "similarity": null, "seconds": 26.6, "sample": [882.56, 883.0], "embedding": null}]}
            """
        let legacy = try XCTUnwrap(Voices.read(Data(json.utf8)))
        let current = try XCTUnwrap(Voices.read(Data(currentJSON.utf8)))
        XCTAssertEqual(legacy.voices.map(\.id), ["Persona 1", "Persona 2"])
        XCTAssertEqual(current.voices.map(\.id), ["Speaker 1", "Speaker 2"])
        XCTAssertEqual(legacy.invitees, current.invitees)
        XCTAssertEqual(legacy.voices[0].track, "others")
        XCTAssertEqual(legacy.voices[0].source, "calendar")
        XCTAssertEqual(legacy.voices[0].sample, current.voices[0].sample)
        XCTAssertEqual(current.voices[1].track, "room")
        XCTAssertEqual(Voices.sourceLabel(current.voices[0]), "Del calendario")
    }

    func testAudioAndSegment() {
        XCTAssertEqual(
            Voices.audio(track: "otros", files: ["yo.m4a", "otros.m4a", "otros.recuperado.m4a"]), "otros.recuperado.m4a"
        )
        XCTAssertEqual(Voices.audio(track: "sala", files: ["sala.wav"]), "sala.wav")
        XCTAssertNil(Voices.audio(track: "otros", files: ["yo.m4a"]))
        let short = Voice(id: "Persona 2", track: "otros", seconds: 3, sample: [882.56, 883.0])
        XCTAssertEqual(Voices.segment(short).end, 884.56, accuracy: 0.001)
        let long = Voice(id: "Persona 1", track: "otros", seconds: 60, sample: [-1, 30])
        XCTAssertEqual(Voices.segment(long).start, 0)
        XCTAssertEqual(Voices.segment(long).end, 8)
    }

    func testChangesSentOnSave() {
        let voices = [
            Voice(
                id: "Persona 1", track: "otros", name: "Dan Novak", source: "calendario", seconds: 90, sample: [0, 5]),
            Voice(id: "Persona 2", track: "otros", seconds: 20, sample: [0, 5]),
            Voice(id: "Persona 3", track: "otros", name: "Ana", source: "manual", seconds: 20, sample: [0, 5]),
            Voice(id: "Persona 4", track: "otros", name: "Luis", source: "manual", seconds: 20, sample: [0, 5]),
        ]
        let changes = Voices.changes(voices, typed: ["Persona 2": "  Pablo   Cortón ", "Persona 4": ""])
        XCTAssertEqual(
            changes,
            [
                "Persona 1": "Dan Novak",
                "Persona 2": "Pablo Cortón",
                "Persona 4": "",
            ])
        XCTAssertEqual(Voices.changes([voices[1]], typed: [:]), [:])
    }
}
