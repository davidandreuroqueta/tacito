import Foundation
import TacitoCore
import TacitoSystem

extension PanelController {
    var editedGoals: [Goal]? { goalsEdited ? model.goals : nil }

    func briefLaunched(_ meetingFolder: URL) -> Int {
        let run = briefRuns.launch(meetingFolder.path)
        if folder == meetingFolder {
            model.briefLoading = true
            model.briefError = nil
        }
        return run
    }

    func briefSuperseded(_ meetingFolder: URL) { briefRuns.supersede(meetingFolder.path) }

    func briefFinished(_ meetingFolder: URL, run: Int, _ result: Result<Brief, CommandFailure>) {
        let succeeded = if case .success = result { true } else { false }
        let finish = briefRuns.finish(meetingFolder.path, run: run, succeeded: succeeded)
        if finish.clearFile { clearBrief(meetingFolder) }
        guard folder == meetingFolder else { return }
        model.briefLoading = briefRuns.isRunning(meetingFolder.path)
        guard finish.current else {
            Log.write("brief: dropping the brief of an event this meeting no longer has")
            return
        }
        if case .failure(let failure) = result { model.briefError = failure.message }
        if goalsEdited, case .success(let brief) = result {
            let localGoals = model.goals.filter { goal in !brief.goals.contains { $0.text == goal.text } }
            saveGoals(brief.goals + localGoals)
        }
        loadBrief(meetingFolder)
    }

    private func clearBrief(_ meetingFolder: URL) {
        let goals = meetingFolder == folder ? editedGoals : nil
        Task { [briefWrites] in
            do {
                try await MeetingLock.inBackground(on: briefWrites) {
                    try Archive.rewrite(Before.fileName, in: meetingFolder) { data in
                        Before.cleared(data).flatMap { cleared in
                            goals.map { Before.withGoals(cleared, goals: $0) } ?? cleared
                        }
                    }
                }
            } catch {
                Log.write("brief: not clearing a stale brief: \(PhraseArgument.english(of: error))")
            }
            if folder == meetingFolder { loadBrief(meetingFolder) }
        }
    }
}
