import XCTest

@testable import TacitoCore

final class ConfigTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("tacito-config-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func write(_ name: String, _ json: String) throws -> String {
        let url = directory.appendingPathComponent(name)
        try Data(json.utf8).write(to: url)
        return url.path
    }

    private var missing: String { directory.appendingPathComponent("missing.json").path }

    func testLegacyKeysAreUnderstoodAtAnyPath() throws {
        let path = try write(
            "config.json",
            #"""
            {"segundosParaDetectar": 9, "aviso": "ambos", "yo": "Sam", "vivo": {"transcribir_en_segundo_plano": false},
             "apps": [{"nombre": "Meet", "bundles": ["b"], "navegador": true}]}
            """#)
        let config = Config.load(path: path, legacyPath: missing).config
        XCTAssertEqual(config.detectAfterSeconds, 9)
        XCTAssertEqual(config.prompt, .both)
        XCTAssertEqual(config.me, "Sam")
        XCTAssertFalse(config.live.backgroundTranscription)
        XCTAssertEqual(config.apps, [MeetingApp(name: "Meet", bundles: ["b"], browser: true)])
        XCTAssertEqual(config.meetingsDir, "~/Documents/Tacito")
    }

    func testLoadFallsBackToLegacyPathWithPinnedDefaults() throws {
        let legacy = try write("legacy.json", #"{"segundosParaDetectar": 9}"#)
        let before = try Data(contentsOf: URL(fileURLWithPath: legacy))
        let config = Config.load(path: missing, legacyPath: legacy).config
        XCTAssertEqual(config.detectAfterSeconds, 9)
        XCTAssertEqual(config.meetingsDir, "~/Recordings/meetings")
        XCTAssertEqual(config.me, "Yo")
        XCTAssertEqual(config.ignoredCalendars, ["cumpleaños", "birthdays", "festivos", "holidays"])
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: legacy)), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing))
    }

    func testLegacyPathKeepsExplicitValues() throws {
        let legacy = try write("legacy.json", #"{"carpeta": "/mine", "yo": "Sam", "calendariosIgnorados": []}"#)
        let config = Config.load(path: missing, legacyPath: legacy).config
        XCTAssertEqual(config.meetingsDir, "/mine")
        XCTAssertEqual(config.me, "Sam")
        XCTAssertEqual(config.ignoredCalendars, [])
    }

    func testBrokenLegacyConfigStillGetsTheLegacyDefaults() throws {
        let legacy = try write("legacy.json", "{not json")
        let config = Config.load(path: missing, legacyPath: legacy).config
        XCTAssertEqual(config.meetingsDir, "~/Recordings/meetings")
        XCTAssertEqual(config.me, "Yo")
    }

    func testNewPathWinsOverLegacy() throws {
        let legacy = try write("legacy.json", #"{"yo": "Old", "segundosParaDetectar": 9}"#)
        let path = try write("config.json", #"{"me": "New"}"#)
        let config = Config.load(path: path, legacyPath: legacy).config
        XCTAssertEqual(config.me, "New")
        XCTAssertEqual(config.detectAfterSeconds, Config.default.detectAfterSeconds)
        XCTAssertEqual(config.meetingsDir, "~/Documents/Tacito")
        let broken = try write("config.json", "{not json")
        XCTAssertEqual(
            Config.load(path: broken, legacyPath: legacy),
            ConfigReading(config: .default, problem: .invalidJSON(path: broken)))
    }

    func testNothingOnDiskMeansDefaults() {
        XCTAssertEqual(Config.load(path: missing, legacyPath: missing), ConfigReading(config: .default))
    }

}
