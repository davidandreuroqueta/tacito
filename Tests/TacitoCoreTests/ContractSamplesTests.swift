import XCTest

@testable import TacitoCore

final class ContractSamplesTests: XCTestCase {
    private static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("ContractSamples")

    private func data(_ name: String) throws -> Data {
        try Data(contentsOf: Self.directory.appendingPathComponent("\(name).json"))
    }

    private func legacyData(_ name: String) throws -> Data {
        try Data(contentsOf: Self.directory.appendingPathComponent("legacy-v2/\(name).json"))
    }

    private func line(_ name: String) throws -> String {
        let object = try JSONSerialization.jsonObject(with: data(name))
        return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    func testSummaryDecodes() throws {
        let summary = try XCTUnwrap(After.read(data("summary")))
        XCTAssertEqual(summary.template, "client")
        XCTAssertEqual(
            summary.sections[0].points[0],
            SummaryPoint(text: "Send Bob the Globex pricing sheet", author: .notes, atSeconds: 4))
        XCTAssertEqual(summary.tasks[0].owner, "Sam Taylor")
        XCTAssertEqual(summary.tasks[0].due, "2026-12-05")
    }

    func testBriefDecodes() throws {
        let brief = try XCTUnwrap(Before.read(data("brief")))
        XCTAssertEqual(brief.goals.map(\.text), ["Close the Acme renewal date"])
        XCTAssertTrue(brief.ai)
        XCTAssertEqual(brief.previous[0].title, "Acme quarterly review")
        XCTAssertEqual(brief.openTasks[0].owner, "Sam Taylor")
    }

    func testVoicesDecode() throws {
        let file = try XCTUnwrap(Voices.read(data("voices")))
        XCTAssertEqual(file.invitees, ["Alice Martin", "Bob Chen"])
        XCTAssertEqual(file.voices.map(\.id), ["Speaker 1", "Speaker 2"])
        XCTAssertEqual(file.voices[0].track, "others")
        XCTAssertEqual(file.voices[0].sample, [0.7, 0.95])
    }

    func testNotesRestoreParagraphTimes() throws {
        let marks = ParagraphMarks.load(
            text: "# Acme renewal\nSend Bob the Globex pricing sheet", json: try data("notes"), at: 99)
        XCTAssertEqual(marks.paragraphs.map(\.time), [1.0, 4.0])
    }

    func testLiveFilesDecode() throws {
        for folder in ["", "legacy-v2/"] {
            let answer = try XCTUnwrap(Live.readAnswers(Data(line(folder + "live-answer").utf8)).first)
            XCTAssertEqual(answer.mode, "summary")
            XCTAssertEqual(answer.coveredUntil, 80)
            let panel = try XCTUnwrap(LivePanel.read(data(folder + "live-panel")))
            XCTAssertEqual(panel.decisions.map(\.text), ["Acme renewal moves to January"])
            XCTAssertEqual(panel.tasks[0].owner, "Bob Chen")
            let segment = try XCTUnwrap(Segment.read(line: line(folder + "live-segment")))
            XCTAssertTrue(segment.isMe)
            XCTAssertEqual(segment.end, 2.0)
            let mention = try JSONDecoder().decode(
                Mention.self, from: LegacyKeys.upgrade(.liveMention, data(folder + "live-mention")))
            XCTAssertEqual(mention.reason, "name")
        }
    }

    func testSamplesThatSayMinuteDecodeLikeTheCurrentOnes() throws {
        let old = "legacy-minute/"
        XCTAssertEqual(After.read(try data(old + "summary")), After.read(try data("summary")))
        XCTAssertEqual(After.read(try data(old + "summary"))?.tasks.first?.atSeconds, 40)
        XCTAssertEqual(LivePanel.read(try data(old + "live-panel")), LivePanel.read(try data("live-panel")))
        XCTAssertEqual(LivePanel.read(try data(old + "live-panel"))?.decisions.first?.atSeconds, 12)
        XCTAssertEqual(
            Live.readAnswers(Data(try line(old + "live-answer").utf8)),
            Live.readAnswers(Data(try line("live-answer").utf8)))
        XCTAssertEqual(Live.readAnswers(Data(try line(old + "live-answer").utf8)).first?.atSeconds, 80)
        let mention = try JSONDecoder().decode(
            Mention.self, from: LegacyKeys.upgrade(.liveMention, data(old + "live-mention")))
        XCTAssertEqual(
            mention,
            try JSONDecoder().decode(Mention.self, from: LegacyKeys.upgrade(.liveMention, data("live-mention"))))
        let cards = try XCTUnwrap(Card.readStored(data(old + "live-cards")))
        XCTAssertEqual(cards, Card.readStored(try data("live-cards")))
        XCTAssertEqual(cards.first?.atSeconds, 12)
    }

    func testAfterCommandsDecode() throws {
        struct Counts: Decodable {
            let template: String
            let sections: Int
            let tasks: Int
        }
        let counts = try PipelineCommand.parse(Counts.self, output: line("stdout-after"), code: 0).get()
        XCTAssertEqual(counts.template, "client")
        XCTAssertEqual(counts.tasks, 2)
        let task = try PipelineCommand.parse(TaskResponse.self, output: line("stdout-task"), code: 0).get()
        XCTAssertEqual(task.task.id, 1)
        XCTAssertTrue(task.task.done)
        let email = try PipelineCommand.parse(EmailDraft.self, output: line("stdout-email"), code: 0).get()
        XCTAssertEqual(email.subject, "Acme quarterly review follow-up")
        XCTAssertEqual(email.to, ["alice.martin@acme.example", "bob.chen@globex.example"])
    }

    func testConnectionsDecode() throws {
        let connections = try PipelineCommand.parse(
            ConnectionsResponse.self, output: line("stdout-connections"), code: 0
        ).get()
        XCTAssertEqual(
            connections.clients.map(\.id),
            ["claude-code", "claude-desktop", "codex", "cursor", "vscode", "gemini", "devin", "opencode"])
        let known = Set(AIClients.all(python: "/x").map(\.id))
        XCTAssertTrue(connections.clients.allSatisfy { known.contains($0.id) })
    }

    func testSettingsAndPluginGalleryDecode() throws {
        let settings = try PipelineCommand.parse(SettingsResponse.self, output: line("stdout-settings"), code: 0).get()
        XCTAssertFalse(settings.settings.engines.isEmpty)
        XCTAssertFalse(settings.settings.llm.provider.isEmpty)
        let catalog = try PipelineCommand.parse(CatalogResponse.self, output: line("stdout-plugins-catalog"), code: 0)
            .get()
        XCTAssertFalse(catalog.plugins.isEmpty)
        XCTAssertTrue(catalog.plugins.allSatisfy { $0.display.bundled })
        let listed = try PipelineCommand.parse(PluginsResponse.self, output: line("stdout-plugins-list"), code: 0).get()
        XCTAssertFalse(listed.plugins.isEmpty)
        let sent = try PipelineCommand.parse(MeetingSendResponse.self, output: line("stdout-send"), code: 0).get()
        XCTAssertEqual(sent.plugin, "sharepoint")
        XCTAssertEqual(sent.send.state, .sent)
        XCTAssertNotNil(sent.send.detail)
        let usage = try PipelineCommand.parse(UsageReport.self, output: line("stdout-usage"), code: 0).get()
        XCTAssertEqual(usage.calls, usage.total.calls)
        let models = try PipelineCommand.parse(ModelList.self, output: line("stdout-models"), code: 0).get()
        XCTAssertFalse(models.provider.isEmpty)
        let ask = try PipelineCommand.parse(AskResponse.self, output: line("stdout-ask"), code: 0).get()
        XCTAssertNotNil(ask.session)
    }

    func testAskAndGlossaryDecode() throws {
        let ask = try PipelineCommand.parse(AskResponse.self, output: line("stdout-ask"), code: 0).get()
        XCTAssertFalse(ask.answer.isEmpty)
        XCTAssertEqual(ask.sources.map(\.title), ["Acme quarterly review"])
        let glossary = try PipelineCommand.parse(GlossaryResponse.self, output: line("stdout-glossary"), code: 0).get()
        XCTAssertEqual(glossary, GlossaryResponse(terms: ["Globex"], base: []))
    }

    func testLiveCommandsDecode() throws {
        let parsed = PipelineCommand.parse(LiveAnswer.self, output: try line("stdout-live-mode"), code: 0)
        guard case .success(let answer) = parsed else {
            return XCTFail("live answer expected")
        }
        XCTAssertEqual(answer.atSeconds, 80)
        let segments = try PipelineCommand.parse(SegmentsResponse.self, output: line("stdout-live-segments"), code: 0)
            .get()
        XCTAssertEqual(segments.coveredUntil, 80)
        XCTAssertFalse(segments.segments.isEmpty)
        let panel = try PipelineCommand.parse(LivePanel.self, output: line("stdout-live-panel"), code: 0).get()
        XCTAssertEqual(panel.decisions.count, 1)
        let update = try PipelineCommand.parse(CatchUp.self, output: line("stdout-live-transcribe"), code: 0).get()
        XCTAssertEqual(update.coveredUntil, 80)
        XCTAssertEqual(update.mentions.first?.reason, "name")
    }

    func testSearchResultDecodesSample() throws {
        for name in ["stdout-search", "stdout-list"] {
            let rows = try XCTUnwrap(PipelineCommand.read([SearchResult].self, data(name)))
            let row = try XCTUnwrap(rows.first)
            XCTAssertEqual(row.title, "Acme quarterly review")
            XCTAssertEqual(row.date, "2026-12-02 10:00")
            XCTAssertEqual(row.durationMin, 1)
            XCTAssertEqual(row.app, "Teams")
            XCTAssertEqual(row.participants, ["Alice Martin", "Bob Chen", "Sam Taylor"])
            XCTAssertTrue(row.folder.hasSuffix("2026-12-02_1000_Acme-quarterly-review"))
        }
        let found = try XCTUnwrap(PipelineCommand.read([SearchResult].self, data("stdout-search")))
        XCTAssertNotNil(found[0].snippet)
    }

    func testPipelineAnswersKeepTheirSamplesOnThePipelineSide() throws {
        for name in ["stdout-process", "stdout-import", "stdout-name-voices"] {
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data(name)) as? [String: Any])
            XCTAssertNotNil(object["folder"], name)
            XCTAssertNotNil(object["state"], name)
        }
    }

    func testBriefAndPersonCommandsDecode() throws {
        let brief = try Before.parse(output: line("stdout-brief-event"), code: 0).get()
        XCTAssertEqual(brief.goals.map(\.text), ["Close the Acme renewal date"])
        let person = try XCTUnwrap(PipelineCommand.read(PersonProfile.self, data("stdout-mcp-person")))
        XCTAssertEqual(person.name, "Alice Martin")
        XCTAssertEqual(person.totalMeetings, 1)
    }

    func testAgendaConfigAndMetaDecode() throws {
        let agenda = try JSONDecoder().decode(TodayAgenda.self, from: data("today-agenda"))
        XCTAssertEqual(agenda.date, "2026-12-02")
        XCTAssertEqual(agenda.events.map(\.title), ["Acme quarterly follow-up", "Globex kickoff"])
        let config = try JSONDecoder().decode(Config.self, from: data("config"))
        XCTAssertEqual(config.detectAfterSeconds, 5)
        XCTAssertEqual(config.me, "Me")
        XCTAssertEqual(config.meetingsDir, "~/Documents/Tacito")
        XCTAssertEqual(config.python, "/path/to/pipeline/.venv/bin/python")
        let legacyAgenda = LegacyKeys.upgrade(.todayAgenda, try legacyData("today-agenda"))
        XCTAssertEqual(try JSONDecoder().decode(TodayAgenda.self, from: legacyAgenda), agenda)
        let legacyConfig = try XCTUnwrap(Config.read(try legacyData("config"), legacy: true)).config
        XCTAssertEqual(legacyConfig.detectAfterSeconds, 5)
        XCTAssertEqual(legacyConfig.me, "Yo")
        XCTAssertEqual(legacyConfig.meetingsDir, "~/Recordings/meetings")
        XCTAssertEqual(legacyConfig.ignoredCalendars, ["cumpleaños", "birthdays", "festivos", "holidays"])
        let meta = try XCTUnwrap(JSONSerialization.jsonObject(with: data("meta.created")) as? [String: Any])
        XCTAssertEqual(meta["state"] as? String, "recorded")
        XCTAssertEqual(meta["title"] as? String, "Acme quarterly review")
        XCTAssertEqual(meta["version"] as? Int, LegacyKeys.metaVersion)
    }
}
