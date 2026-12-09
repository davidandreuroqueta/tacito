import XCTest

@testable import TacitoCore

final class LegacyKeysTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func legacySample(_ name: String) throws -> Data {
        let folder = name == "live-cards" ? "legacy-minute" : "legacy-v2"
        return try Data(contentsOf: Self.root.appendingPathComponent("Tests/ContractSamples/\(folder)/\(name).json"))
    }

    private func object(_ json: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)
    }

    private func upgraded(_ kind: LegacyKeys.Kind, _ json: String) throws -> NSObject {
        try XCTUnwrap(LegacyKeys.upgrade(kind, object: object(json)) as? NSObject)
    }

    private func expected(_ json: String) throws -> NSObject {
        try XCTUnwrap(object(json) as? NSObject)
    }

    func testTableMatchesPipelineJSON() throws {
        struct PipelineTable: Decodable {
            struct Kind: Decodable {
                let rename: [String: String]
                let values: [String: [String: String]]
            }
            let kinds: [String: Kind]
            let files: [String: String]
        }
        let data = try Data(contentsOf: Self.root.appendingPathComponent("pipeline/tacito/legacy_keys.json"))
        let pipeline = try JSONDecoder().decode(PipelineTable.self, from: data)
        XCTAssertEqual(Set(pipeline.kinds.keys), Set(LegacyKeys.Kind.allCases.map(\.rawValue)))
        for kind in LegacyKeys.Kind.allCases {
            let mine = try XCTUnwrap(LegacyKeys.table[kind], kind.rawValue)
            let theirs = try XCTUnwrap(pipeline.kinds[kind.rawValue], kind.rawValue)
            XCTAssertEqual(mine.rename, theirs.rename, kind.rawValue)
            XCTAssertEqual(mine.values, theirs.values, kind.rawValue)
        }
        XCTAssertEqual(MeetingFiles.legacyNames, pipeline.files)
    }

    func testUpgradeMetaSample() throws {
        let data = LegacyKeys.upgrade(.meta, try legacySample("meta.processed"))
        let meta = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(meta["state"] as? String, "transcribed")
        XCTAssertEqual(meta["version"] as? Int, 3)
        XCTAssertEqual(meta["title"] as? String, "Acme quarterly review")
        XCTAssertNil(meta["estado"])
        let event = try XCTUnwrap(meta["event"] as? [String: Any])
        XCTAssertEqual((event["attendees"] as? [[String: Any]])?.first?["name"] as? String, "Alice Martin")
        XCTAssertEqual((meta["inserted_silence_s"] as? [String: Any])?["others"] as? Double, 0.2)
        XCTAssertEqual((meta["screen"] as? [String: Any])?["file"] as? String, "pantalla.mp4")
    }

    func testUpgradedLegacySampleHasTheKeysOfTheCurrentSample() throws {
        let current = try Data(
            contentsOf: Self.root.appendingPathComponent("Tests/ContractSamples/meta.processed.json"))
        let upgraded = LegacyKeys.upgrade(.meta, try legacySample("meta.processed"))
        XCTAssertEqual(try KeyPaths.of(upgraded), try KeyPaths.of(current))
    }

    func testUpgradeIsIdempotentForEverySample() throws {
        let samples: [LegacyKeys.Kind: String] = [
            .meta: "meta.processed", .transcript: "transcript", .voices: "voices", .voiceLibrary: "voice-library",
            .notes: "notes", .summary: "summary", .brief: "brief", .liveState: "live-state",
            .liveSegment: "live-segment", .liveAnswer: "live-answer", .livePanel: "live-panel",
            .liveMention: "live-mention", .liveCards: "live-cards", .config: "config", .todayAgenda: "today-agenda",
        ]
        XCTAssertEqual(Set(samples.keys), Set(LegacyKeys.Kind.allCases))
        for (kind, name) in samples {
            let source = try JSONSerialization.jsonObject(with: legacySample(name))
            let once = try XCTUnwrap(LegacyKeys.upgrade(kind, object: source) as? NSObject, name)
            XCTAssertNotEqual(once, source as? NSObject, name)
            XCTAssertEqual(LegacyKeys.upgrade(kind, object: once) as? NSObject, once, name)
        }
    }

    func testSecondsFieldFromEveryEraBecomesAtS() throws {
        for key in ["minuto", "minute", "at_s"] {
            XCTAssertEqual(
                try upgraded(.liveMention, #"{"\#(key)": 4.0, "text": "x"}"#),
                try expected(#"{"at_s": 4.0, "text": "x"}"#), key)
            XCTAssertEqual(
                try upgraded(.summary, #"{"tasks": [{"\#(key)": 4}], "sections": [{"points": [{"\#(key)": 5}]}]}"#),
                try expected(#"{"tasks": [{"at_s": 4}], "sections": [{"points": [{"at_s": 5}]}]}"#),
                key)
            XCTAssertEqual(
                try upgraded(.livePanel, #"{"questions": [{"\#(key)": 6}]}"#),
                try expected(#"{"questions": [{"at_s": 6}]}"#), key)
            XCTAssertEqual(try upgraded(.liveAnswer, #"{"\#(key)": 7.0}"#), try expected(#"{"at_s": 7.0}"#), key)
        }
        XCTAssertEqual(
            try upgraded(.liveCards, #"[{"id": "a", "minute": 7.0}, {"id": "b", "at_s": 8.0}]"#),
            try expected(#"[{"id": "a", "at_s": 7.0}, {"id": "b", "at_s": 8.0}]"#))
        XCTAssertEqual(try upgraded(.liveAnswer, #"{"modo": "minuto"}"#), try expected(#"{"mode": "minute"}"#))
    }

    func testMetaValuesAndVersion() throws {
        XCTAssertEqual(
            try upgraded(
                .meta, #"{"version": 2, "estado": "transcrita", "titulo_origen": "calendario", "tipo": "reunion"}"#),
            try expected(#"{"version": 3, "state": "transcribed", "title_source": "calendar", "kind": "meeting"}"#))
        XCTAssertEqual(
            try upgraded(.meta, #"{"version": 1, "app": "Presencial"}"#),
            try expected(#"{"version": 1, "app": "In person"}"#))
        XCTAssertEqual(try upgraded(.meta, #"{"estado": "error"}"#), try expected(#"{"state": "error"}"#))
    }

    func testNewKeyWinsAndUnknownKeysSurvive() throws {
        XCTAssertEqual(
            try upgraded(.meta, #"{"title": "New", "titulo": "Old", "mi_campo": {"estado": 1}}"#),
            try expected(#"{"title": "New", "mi_campo": {"estado": 1}}"#))
        XCTAssertEqual(
            try upgraded(.meta, #"{"event": {"titulo": "Acme", "start": "2026"}, "state": "grabada"}"#),
            try expected(#"{"event": {"title": "Acme", "start": "2026"}, "state": "recorded"}"#))
    }

    func testDataKeyedMapsAreNotRenamed() throws {
        XCTAssertEqual(
            try upgraded(.voiceLibrary, #"{"personas": {"voz": [{"huella": [0.1], "voz": "Persona 1"}]}}"#),
            try expected(#"{"people": {"voz": [{"embedding": [0.1], "voice": "Persona 1"}]}}"#))
        XCTAssertEqual(
            try upgraded(
                .summary,
                #"""
                {"tareas": [{"texto": "x", "links": {"tareas": {"ref": "A-1"}}}],
                 "secciones": [{"titulo": "estado", "puntos": []}]}
                """#),
            try expected(
                #"""
                {"tasks": [{"text": "x", "links": {"tareas": {"ref": "A-1"}}}],
                 "sections": [{"title": "estado", "points": []}]}
                """#))
        XCTAssertEqual(
            try upgraded(.config, #"{"correcciones": {"motor": "Motor"}}"#),
            try expected(#"{"corrections": {"motor": "Motor"}}"#))
    }

    func testLegacyLinearFieldsBecomeLinks() throws {
        XCTAssertEqual(
            try upgraded(
                .summary, #"{"tareas": [{"id": 1, "texto": "x", "linear": "ACME-1", "linear_url": "https://l/1"}]}"#),
            try expected(
                #"{"tasks": [{"id": 1, "text": "x", "links": {"linear": {"ref": "ACME-1", "url": "https://l/1"}}}]}"#))
        XCTAssertEqual(
            try upgraded(.summary, #"{"tasks": [{"linear": "OLD-1", "links": {"linear": {"ref": "NEW-1"}}}]}"#),
            try expected(#"{"tasks": [{"links": {"linear": {"ref": "NEW-1"}}}]}"#))
    }

    func testGarbageIsReturnedUnchanged() throws {
        let garbage = Data("{not json".utf8)
        XCTAssertEqual(LegacyKeys.upgrade(.meta, garbage), garbage)
        XCTAssertEqual(LegacyKeys.upgrade(.meta, Data()), Data())
        for json in [
            "[]", #""x""#, "null", "3", #"{"tareas": "no"}"#, #"{"tareas": [1, null]}"#, #"{"evento": [1]}"#,
            #"{"asistentes": {"nombre": 1}}"#,
        ] {
            for kind in LegacyKeys.Kind.allCases {
                let once = try upgraded(kind, json)
                XCTAssertEqual(LegacyKeys.upgrade(kind, object: once) as? NSObject, once, "\(kind) \(json)")
            }
        }
        XCTAssertEqual(try upgraded(.summary, #"{"tareas": "no"}"#), try expected(#"{"tasks": "no"}"#))
    }
}

enum KeyPaths {
    static func of(_ data: Data) throws -> Set<String> {
        of(try JSONSerialization.jsonObject(with: data))
    }

    static func of(_ object: Any) -> Set<String> {
        var paths = Set<String>()
        walk(object, "", &paths)
        return paths
    }

    private static func walk(_ node: Any, _ prefix: String, _ paths: inout Set<String>) {
        if let object = node as? [String: Any] {
            for (key, value) in object {
                let path = prefix.isEmpty ? key : "\(prefix).\(key)"
                paths.insert(path)
                walk(value, path, &paths)
            }
        } else if let list = node as? [Any] {
            for item in list { walk(item, "\(prefix)[]", &paths) }
        }
    }
}
