import Foundation
import TacitoCore

@MainActor
enum PhoneAndPlayerCapture {
    static let total = 5

    static func scenarios(_ today: String) -> [(String, (MainModel) -> Void)] {
        [
            ("36-meeting-player", { model in player(model, scrolledAway: false) }),
            ("37-meeting-player-scrolled-away", { model in player(model, scrolledAway: true) }),
            (
                "38-import-working",
                { model in meetings(model, today, .working(on: "acme.tacito", position: 1, total: 2)) }
            ),
            ("39-import-already-there", alreadyThere),
            (
                "40-import-refused",
                { model in meetings(model, today, notice(file: "budget.pdf", .anotherKindOfFile)) }
            ),
        ]
    }

    private static func player(_ model: MainModel, scrolledAway: Bool) {
        WorkspaceCapture.meeting(model, tab: .transcript, chat: false)
        model.assistantOpen = false
        let position = 2193.0
        var session = ReadingSession(speed: .brisk)
        session.load(duration: 3480)
        session.play()
        session.jump(to: position, in: model.meeting.turns, reveal: false)
        session.scrolled(turnVisible: !scrolledAway)
        model.meeting.player.show(session, at: position)
    }

    private static func alreadyThere(_ model: MainModel) {
        WorkspaceCapture.meeting(model, tab: .summary, chat: false)
        let there = ImportedMeeting(folder: "/missing/meeting/a", title: L10n.fixture("Acme product committee"))
        model.importNotice = notice(file: "acme.tacito", .alreadyThere(there))
    }

    private static func meetings(_ model: MainModel, _ today: String, _ notice: ImportNotice?) {
        model.section = .meetings
        model.recent = WorkspaceCapture.recent(today)
        model.importNotice = notice
    }

    private static func notice(file: String, _ outcome: PhoneImportOutcome) -> ImportNotice? {
        PhoneImportReport(entries: [.init(file: file, outcome: outcome)]).notice
    }
}
