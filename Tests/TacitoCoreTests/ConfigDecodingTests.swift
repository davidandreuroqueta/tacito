import XCTest

@testable import TacitoCore

final class ConfigDecodingTests: XCTestCase {
    func testConfigDecodesNewKeys() throws {
        let reading = try XCTUnwrap(
            Config.read(
                Data(
                    #"""
                    {"meetings_dir": "/m", "detect_after_s": 9, "end_after_s": 8, "max_hours": 2, "min_seconds": 7,
                     "prompt": "both", "system_audio": "global", "use_calendar": false, "calendar_margin_min": 3,
                     "ignored_calendars": ["x"], "python": "/venv/python", "use_meeting_microphone": false,
                     "live": {"background_transcription": false}, "me": "Sam",
                     "apps": [{"name": "Meet", "bundles": ["com.example.meet"], "browser": true}]}
                    """#.utf8)))
        XCTAssertNil(reading.problem)
        XCTAssertEqual(
            reading.config,
            Config(
                meetingsDir: "/m", apps: [MeetingApp(name: "Meet", bundles: ["com.example.meet"], browser: true)],
                detectAfterSeconds: 9, endAfterSeconds: 8, maxHours: 2, minSeconds: 7, prompt: .both,
                systemAudio: .global, useCalendar: false, calendarMarginMin: 3, ignoredCalendars: ["x"],
                python: "/venv/python", useMeetingMicrophone: false,
                live: LiveConfig(backgroundTranscription: false), me: "Sam"))
    }

    func testConfigEncodesNewKeys() throws {
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Config.default)) as? [String: Any]
        XCTAssertEqual(
            Set(try XCTUnwrap(encoded).keys),
            [
                "meetings_dir", "apps", "detect_after_s", "end_after_s", "max_hours", "min_seconds", "prompt",
                "system_audio",
                "use_calendar", "calendar_margin_min", "ignored_calendars", "python", "use_meeting_microphone", "live",
                "me",
            ])
        let app = try XCTUnwrap((encoded?["apps"] as? [[String: Any]])?.last)
        XCTAssertEqual(Set(app.keys), ["name", "bundles", "browser"])
        XCTAssertEqual(try XCTUnwrap(Config.read(try JSONEncoder().encode(Config.default))).config, Config.default)
    }

    func testConfigDefaults() {
        let defaults = Config.default
        XCTAssertEqual(defaults.meetingsDir, "~/Documents/Tacito")
        XCTAssertEqual(defaults.me, "Me")
        XCTAssertEqual(defaults.ignoredCalendars, ["birthdays", "holidays"])
        XCTAssertEqual(defaults.python, "")
        XCTAssertEqual(defaults.apps.last?.name, "Browser")
        XCTAssertEqual(defaults.prompt, .auto)
        XCTAssertTrue(Config.path.hasSuffix("/.config/tacito/config.json"))
        XCTAssertTrue(Config.legacyPath.hasSuffix("/.config/reuniones/config.json"))
        XCTAssertTrue(Agenda.path.hasSuffix("/.config/tacito/today-agenda.json"))
    }

    func testOneWrongValueDoesNotDiscardTheRest() throws {
        let reading = try XCTUnwrap(
            Config.read(Data(#"{"max_hours": "4", "python": "/venv/python", "prompt": "Panel"}"#.utf8)))
        XCTAssertEqual(reading.config.python, "/venv/python")
        XCTAssertEqual(reading.config.maxHours, Config.default.maxHours)
        XCTAssertEqual(reading.config.prompt, .panel)
        XCTAssertEqual(reading.problem, .invalidValues(path: "", keys: ["max_hours"]))
    }

    func testUnknownChoicesAreReportedNotGuessed() throws {
        let reading = try XCTUnwrap(Config.read(Data(#"{"system_audio": "everything", "prompt": "loud"}"#.utf8)))
        XCTAssertEqual(reading.config.systemAudio, .app)
        XCTAssertEqual(reading.config.prompt, .auto)
        XCTAssertEqual(reading.problem, .invalidValues(path: "", keys: ["prompt", "system_audio"]))
        let global = try XCTUnwrap(Config.read(Data(#"{"system_audio": "Global"}"#.utf8)))
        XCTAssertEqual(global.config.systemAudio, .global)
    }

    func testWrongValuesFallBackToTheGivenConfig() throws {
        var previous = Config.default
        previous.maxHours = 2
        let reading = try XCTUnwrap(Config.read(Data(#"{"max_hours": "4"}"#.utf8), fallback: previous))
        XCTAssertEqual(reading.config.maxHours, 2)
    }

    func testAMissingKeyTakesItsDefaultNotTheLastValue() throws {
        var previous = Config.default
        previous.maxHours = 2
        previous.prompt = .panel
        previous.me = "Sam"
        let reading = try XCTUnwrap(Config.read(Data(#"{"me": "Alex"}"#.utf8), fallback: previous))
        XCTAssertEqual(reading.config.maxHours, Config.default.maxHours)
        XCTAssertEqual(reading.config.prompt, Config.default.prompt)
        XCTAssertEqual(reading.config.me, "Alex")
        XCTAssertNil(reading.problem)
    }

    func testAWrongChoiceKeepsTheLastValidOne() throws {
        var previous = Config.default
        previous.prompt = .notification
        let reading = try XCTUnwrap(Config.read(Data(#"{"prompt": "loud"}"#.utf8), fallback: previous))
        XCTAssertEqual(reading.config.prompt, .notification)
        let wrongType = try XCTUnwrap(Config.read(Data(#"{"prompt": 3}"#.utf8), fallback: previous))
        XCTAssertEqual(wrongType.config.prompt, .notification)
        XCTAssertEqual(wrongType.problem, .invalidValues(path: "", keys: ["prompt"]))
    }

    func testPartialConfig() throws {
        let json = #"{"prompt": "panel", "engine": "whisper_cpp"}"#.data(using: .utf8)!
        let config = try JSONDecoder().decode(Config.self, from: json)
        XCTAssertEqual(config.prompt, .panel)
        XCTAssertEqual(config.meetingsDir, Config.default.meetingsDir)
        XCTAssertEqual(config.app(for: "com.microsoft.teams2.modulehost")?.name, "Teams")
    }

    func testConfigIgnoresPipelineKey() throws {
        let json = #"{"pipeline": "/x", "prompt": "panel"}"#.data(using: .utf8)!
        let config = try JSONDecoder().decode(Config.self, from: json)
        XCTAssertEqual(config.prompt, .panel)
    }

}
