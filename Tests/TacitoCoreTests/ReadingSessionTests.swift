import XCTest

@testable import TacitoCore

final class ReadingSessionTests: XCTestCase {
    private static func turn(_ index: Int, _ start: Double, _ end: Double) -> Turn {
        var turn = Turn(speaker: "Alice Martin", start: start, end: end, text: "Turn \(index)", isMe: false)
        turn.index = index
        return turn
    }

    private let turns = [turn(0, 0, 9), turn(1, 10, 19), turn(2, 20, 40), turn(3, 25, 27), turn(4, 50, 59)]

    private func playing(at position: Double = 0) -> ReadingSession {
        var session = ReadingSession()
        session.load(duration: 60)
        session.play()
        session.advance(to: position, in: turns)
        return session
    }

    func testAMeetingWithoutAudioCannotBePlayed() {
        var session = ReadingSession()
        XCTAssertFalse(session.available)
        session.load(duration: -1)
        XCTAssertFalse(session.available)
        session.load(duration: 60)
        XCTAssertTrue(session.available)
    }

    func testAPositionStaysInsideTheRecording() {
        let session = playing()
        XCTAssertEqual(session.clamped(-5), 0)
        XCTAssertEqual(session.clamped(12), 12)
        XCTAssertEqual(session.clamped(70), 60)
    }

    func testPlayingAtTheEndStartsAgain() {
        let session = playing()
        XCTAssertEqual(session.startingPoint(60), 0)
        XCTAssertEqual(session.startingPoint(59.9), 0)
        XCTAssertEqual(session.startingPoint(30), 30)
    }

    func testNothingIsHighlightedBeforePlaying() {
        var session = ReadingSession()
        session.load(duration: 60)
        session.advance(to: 12, in: turns)
        XCTAssertNil(session.turn)
        XCTAssertEqual(session.reveals, 0)
        XCTAssertFalse(session.offersToFollow)
    }

    func testEachNewTurnIsRevealedOnce() {
        var session = playing()
        XCTAssertEqual(session.turn, 0)
        XCTAssertEqual(session.reveals, 1)
        session.advance(to: 5, in: turns)
        XCTAssertEqual(session.reveals, 1)
        session.advance(to: 12, in: turns)
        XCTAssertEqual(session.focus, 1)
        XCTAssertEqual(session.reveals, 2)
    }

    func testTheTranscriptDoesNotJumpBackAfterAnInterruption() {
        var session = playing(at: 21)
        session.advance(to: 25, in: turns)
        XCTAssertEqual(session.focus, 3)
        let reveals = session.reveals
        session.advance(to: 30, in: turns)
        XCTAssertEqual(session.turn, 2)
        XCTAssertEqual(session.focus, 3)
        XCTAssertEqual(session.reveals, reveals)
        session.advance(to: 51, in: turns)
        XCTAssertEqual(session.focus, 4)
        XCTAssertEqual(session.reveals, reveals + 1)
    }

    func testScrollingAwayStopsFollowingUntilThePersonComesBack() {
        var session = playing()
        session.scrolled(turnVisible: false)
        XCTAssertTrue(session.offersToFollow)
        let reveals = session.reveals
        session.advance(to: 12, in: turns)
        XCTAssertEqual(session.turn, 1)
        XCTAssertEqual(session.reveals, reveals)
        session.scrolled(turnVisible: true)
        XCTAssertFalse(session.offersToFollow)
        session.advance(to: 21, in: turns)
        XCTAssertEqual(session.reveals, reveals + 1)
    }

    func testAskingToFollowRevealsTheTurnBeingPlayed() {
        var session = playing()
        session.scrolled(turnVisible: false)
        session.advance(to: 12, in: turns)
        let reveals = session.reveals
        session.follow()
        XCTAssertTrue(session.following)
        XCTAssertEqual(session.focus, 1)
        XCTAssertEqual(session.reveals, reveals + 1)
    }

    func testPausingAndResumingKeepsThePlaceOfTheReader() {
        var session = playing(at: 12)
        session.scrolled(turnVisible: false)
        let reveals = session.reveals
        session.pause()
        XCTAssertFalse(session.playing)
        XCTAssertTrue(session.offersToFollow)
        session.play()
        session.advance(to: 12, in: turns)
        XCTAssertFalse(session.following)
        XCTAssertEqual(session.reveals, reveals)
    }

    func testJumpingFollowsAgainAndRevealsOnlyWhenAsked() {
        var session = playing()
        session.scrolled(turnVisible: false)
        let reveals = session.reveals
        session.jump(to: 51, in: turns, reveal: false)
        XCTAssertEqual(session.turn, 4)
        XCTAssertTrue(session.following)
        XCTAssertEqual(session.reveals, reveals)
        session.jump(to: 12, in: turns)
        XCTAssertEqual(session.focus, 1)
        XCTAssertEqual(session.reveals, reveals + 1)
    }

    func testScrollingBeforePlayingChangesNothing() {
        var session = ReadingSession()
        session.load(duration: 60)
        session.scrolled(turnVisible: false)
        XCTAssertTrue(session.following)
    }

    func testTheTurnAtAMomentIsTheOneBeingSpoken() {
        XCTAssertNil(MeetingTranscript.turn(at: -1, in: turns))
        XCTAssertEqual(MeetingTranscript.turn(at: 3, in: turns), 0)
        XCTAssertEqual(MeetingTranscript.turn(at: 9.5, in: turns), 0)
        XCTAssertEqual(MeetingTranscript.turn(at: 26, in: turns), 3)
        XCTAssertEqual(MeetingTranscript.turn(at: 30, in: turns), 2)
        XCTAssertEqual(MeetingTranscript.turn(at: 45, in: turns), 2)
        XCTAssertNil(MeetingTranscript.turn(at: 3, in: []))
    }

    func testATurnStartsALittleBeforeItsFirstWord() {
        XCTAssertEqual(MeetingTranscript.start(of: turns[0]), 0)
        XCTAssertEqual(MeetingTranscript.start(of: turns[1]), 10 - MeetingTranscript.lead)
        XCTAssertEqual(MeetingTranscript.turn(at: MeetingTranscript.start(of: turns[1]) + 0.3, in: turns), 1)
    }

    func testEveryTrackOfAMeetingIsPlayed() {
        XCTAssertEqual(
            MeetingTranscript.audioFiles(["meta.json", "others.m4a", "me.m4a", "me.recovered.m4a", "screen.mp4"]),
            ["me.recovered.m4a", "others.m4a"])
        XCTAssertEqual(MeetingTranscript.audioFiles(["room.m4a"]), ["room.m4a"])
        XCTAssertEqual(MeetingTranscript.audioFiles(["meta.json"]), [])
    }
}

final class PlaybackSpeedTests: XCTestCase {
    override func tearDown() { L10n.language = nil }

    func testSpeedsGoFromThreeQuartersToDouble() {
        XCTAssertEqual(PlaybackSpeed.allCases.map(\.rawValue), [0.75, 1, 1.25, 1.5, 1.75, 2])
    }

    func testSpeedsAreWrittenAsTheLanguageDoes() {
        L10n.language = "en"
        XCTAssertEqual(PlaybackSpeed.allCases.map(\.label), ["0.75×", "1×", "1.25×", "1.5×", "1.75×", "2×"])
        L10n.language = "es"
        XCTAssertEqual(PlaybackSpeed.brisk.label, "1,25×")
    }
}
