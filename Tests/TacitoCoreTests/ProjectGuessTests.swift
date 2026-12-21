import XCTest

@testable import TacitoCore

final class ProjectGuessTests: XCTestCase {
    private let acme = ["Alice Martin", "alice@acme.example", "Bob Chen"]
    private let globex = ["Carla Ruiz", "carla@globex.example", "Dan Ortiz"]

    private func sample(
        _ title: String, _ people: [String], _ project: String?, source: ProjectSource = .you, series: String? = nil,
        day: Int = 1
    ) -> ProjectSample {
        ProjectSample(
            title: title, participants: people + ["Sam Taylor"], series: series, project: project, source: source,
            start: String(format: "2030-01-%02dT10:00:00+01:00", day))
    }

    func testNoHistoryAsksWithoutSuggestion() {
        let guess = ProjectGuess.make(title: "Teams 9:12", participants: [], series: nil, history: [])
        XCTAssertEqual(guess.level, .ask)
        XCTAssertNil(guess.decision)
        XCTAssertEqual(guess.ranked, [])
    }

    func testSameSeriesThreeTimesIsAssignedAlone() {
        let history =
            (1...3).map { sample("Weekly sync", acme, "Acme", series: "S1", day: $0) }
            + [sample("Roadmap", globex, "Globex", day: 4)]
        let guess = ProjectGuess.make(title: "Weekly sync", participants: acme, series: "S1", history: history)
        XCTAssertEqual(guess.level, .auto)
        XCTAssertEqual(guess.project, "Acme")
        XCTAssertEqual(guess.reason, .series(3))
        XCTAssertEqual(guess.decision, ProjectDecision(project: "Acme", source: .auto))
        XCTAssertEqual(guess.ranked.first, "Acme")
    }

    func testOneSimilarMeetingIsOnlySuggested() {
        let history = [sample("Pricing review", acme, "Acme", day: 1), sample("Roadmap", globex, "Globex", day: 2)]
        let guess = ProjectGuess.make(title: "Contract call", participants: acme, series: nil, history: history)
        XCTAssertEqual(guess.level, .suggest)
        XCTAssertEqual(guess.project, "Acme")
        XCTAssertEqual(guess.reason, .attendees)
        XCTAssertEqual(guess.decision?.source, .suggested)
    }

    func testTitleAloneCanSuggest() {
        let history = [
            sample("Cerebrito backlog", [], "Cerebrito", day: 1), sample("Roadmap", globex, "Globex", day: 2),
        ]
        let guess = ProjectGuess.make(title: "Cerebrito backlog", participants: [], series: nil, history: history)
        XCTAssertEqual(guess.level, .suggest)
        XCTAssertEqual(guess.reason, .title)
    }

    func testATieBetweenTwoProjectsAsks() {
        let history = [
            sample("Sync", acme, "Acme", series: "S", day: 1), sample("Sync", acme, "Northwind", series: "S", day: 2),
        ]
        for _ in 0..<5 {
            let guess = ProjectGuess.make(title: "Sync", participants: acme, series: "S", history: history)
            XCTAssertEqual(guess.level, .ask)
        }
    }

    func testItsOwnGuessesNeverMakeItAssignAlone() {
        for source in [ProjectSource.suggested, .auto] {
            let history = (1...5).map { sample("Weekly sync", acme, "Acme", source: source, series: "S", day: $0) }
            let guess = ProjectGuess.make(title: "Weekly sync", participants: acme, series: "S", history: history)
            XCTAssertEqual(guess.level, .suggest)
            XCTAssertEqual(guess.project, "Acme")
        }
    }

    func testSplitHistoryAsks() {
        let history = [
            sample("Sync", acme, "Acme", day: 1), sample("Sync", acme, "Globex", day: 2),
            sample("Sync", acme, nil, day: 3),
        ]
        let guess = ProjectGuess.make(title: "Sync", participants: acme, series: nil, history: history)
        XCTAssertEqual(guess.level, .ask)
        XCTAssertNil(guess.project)
    }

    func testNoProjectIsLearnedToo() {
        let history = (1...4).map { sample("Coffee chat", ["Eve Park"], nil, series: "C", day: $0) }
        let guess = ProjectGuess.make(title: "Coffee chat", participants: ["Eve Park"], series: "C", history: history)
        XCTAssertEqual(guess.level, .auto)
        XCTAssertNil(guess.project)
        XCTAssertEqual(guess.decision, ProjectDecision(project: nil, source: .auto))
    }

    func testOwnGuessesWeighLessThanAnswers() {
        let history =
            (1...3).map { sample("Weekly sync", acme, "Globex", source: .auto, series: "S", day: $0) }
            + [sample("Weekly sync", acme, "Acme", source: .you, series: "S", day: 4)]
        let guess = ProjectGuess.make(title: "Weekly sync", participants: acme, series: "S", history: history)
        XCTAssertEqual(guess.project, "Globex")
        XCTAssertEqual(guess.level, .suggest)
    }

    func testCommonPeopleAndMeDoNotCount() {
        let history = (1...4).map { sample("Topic \($0)", ["Zed Lee"], "P\($0)", day: $0) }
        let guess = ProjectGuess.make(
            title: "Other", participants: ["Sam Taylor", "Me Myself"], series: nil, history: history,
            me: ["me myself"])
        XCTAssertEqual(guess.level, .ask)
    }

    func testRankingUsesVotesThenUseThenKnownOrder() {
        let history = [
            sample("Roadmap", globex, "Globex", day: 1), sample("Roadmap", globex, "Globex", day: 2),
            sample("Pricing", acme, "acme", day: 3),
        ]
        let guess = ProjectGuess.make(
            title: "Pricing", participants: acme, series: nil, history: history, known: ["Initech", "Acme"])
        XCTAssertEqual(guess.ranked, ["acme", "Globex", "Initech"])
    }

    func testOnlyTheMostRecentHistoryCounts() {
        let old = (1...3).map { sample("Weekly sync", acme, "Old", series: "S", day: $0) }
        let new = (0..<ProjectGuess.historyLimit).map { _ in sample("Roadmap", globex, "New", day: 9) }
        let guess = ProjectGuess.make(title: "Weekly sync", participants: acme, series: "S", history: old + new)
        XCTAssertEqual(guess.level, .ask)
        XCTAssertEqual(guess.ranked, ["New"])
    }

    func testWordsDropAppsNumbersAndShortWords() {
        XCTAssertEqual(ProjectFeatures.words("Teams 9:12 · Revisión de Pinvest QA"), ["revision", "pinvest"])
        XCTAssertEqual(ProjectFeatures.person("  Álvaro   GÓMEZ "), "alvaro gomez")
        XCTAssertNil(ProjectFeatures.person("   "))
    }
}
