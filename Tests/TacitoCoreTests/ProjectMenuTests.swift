import XCTest

@testable import TacitoCore

final class ProjectMenuTests: XCTestCase {
    func testUndecidedOffersEveryNameNoProjectAndNew() {
        let state = ProjectState(decision: nil, names: ["Acme", "Globex"])
        XCTAssertEqual(state.title, L10n.text("Choose a project"))
        XCTAssertNil(state.status)
        XCTAssertEqual(state.choices, [.project("Acme"), .project("Globex"), .none, .new])
        XCTAssertFalse(state.choices.contains { state.isSelected($0) })
    }

    func testGuessCarriesLevelAndReason() {
        let guess = ProjectGuess(level: .auto, project: "Acme", ranked: ["Acme"], reason: .series(3))
        let state = ProjectState(guess: guess)
        XCTAssertEqual(state.title, "Acme")
        XCTAssertEqual(
            state.status, L10n.text("assigned automatically") + L10n.text(", same calendar series"))
        XCTAssertTrue(state.isSelected(.project("Acme")))
        let suggested = ProjectState(
            guess: ProjectGuess(level: .suggest, project: nil, ranked: [], reason: .attendees))
        XCTAssertEqual(suggested.title, L10n.text("No project"))
        XCTAssertEqual(suggested.status, L10n.text("suggested") + L10n.text(", by the attendees"))
        XCTAssertTrue(suggested.isSelected(.none))
        let titled = ProjectState(decision: ProjectDecision(project: "A", source: .auto), names: [], reason: .title)
        XCTAssertEqual(titled.status, L10n.text("assigned automatically") + L10n.text(", by the title"))
        XCTAssertEqual(
            ProjectState(decision: ProjectDecision(project: "A", source: .suggested), names: []).status,
            L10n.text("suggested"))
    }

    func testChoosingIsTheUsersAnswer() {
        let state = ProjectState(decision: ProjectDecision(project: "Old", source: .imported), names: ["Acme"])
        XCTAssertNil(state.status)
        XCTAssertEqual(state.choices.first, .project("Old"))
        let chosen = state.choosing(.project("Initech"))
        XCTAssertEqual(chosen.decision, ProjectDecision(project: "Initech", source: .you))
        XCTAssertEqual(chosen.names, ["Initech", "Acme"])
        XCTAssertEqual(state.choosing(.none).decision, ProjectDecision(project: nil, source: .you))
        let differentCase = state.choosing(.project("ACME"))
        XCTAssertEqual(differentCase.decision?.project, "Acme")
        XCTAssertEqual(differentCase.names, ["Acme"])
        XCTAssertTrue(differentCase.isSelected(.project("acme")))
        let oldInOtherCase = ProjectState(decision: ProjectDecision(project: "acme", source: .you), names: ["Acme"])
        XCTAssertEqual(oldInOtherCase.choices, [.project("Acme"), .none, .new])
        XCTAssertEqual(state.choosing(.new), state)
        XCTAssertFalse(state.isSelected(.new))
        XCTAssertNil(ProjectChoice.new.decision)
    }

    func testLabels() {
        XCTAssertEqual(ProjectState.label(.project("Acme")), "Acme")
        XCTAssertEqual(ProjectState.label(.none), L10n.text("No project"))
        XCTAssertEqual(ProjectState.label(.new), L10n.text("New project…"))
    }
}
