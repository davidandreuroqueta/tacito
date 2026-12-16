import Foundation
import TacitoCore
import TacitoSystem

struct EventQuestion {
    var events: [MeetingCalendar.Event] = []
    var chosen: MeetingCalendar.Event?
    var asked = false
    var picked = false

    var dismissed: Set<String> {
        guard picked else { return [] }
        return Set(events.map(\.id)).subtracting(chosen.map { [$0.id] } ?? [])
    }
}

private struct EventPayload: @unchecked Sendable {
    let json: [String: Any]?
}

extension RecordingCoordinator {
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    func ask(app: String) {
        let events = EventChoice.distinct(context.candidateEvents(app: app), id: \.id)
        question = EventQuestion(events: events, chosen: events.first, asked: true)
        let labels = EventChoice.options(candidates: events.map(\.reference)).map { $0.label(time: Self.time) }
        context.prompts.ask(
            app: app, title: events.first?.title, detail: questionDetail(events.first), choices: labels)
    }

    func chooseQuestionEvent(_ index: Int) {
        guard question.asked else { return }
        question.chosen = question.events.indices.contains(index) ? question.events[index] : nil
        question.picked = true
        Log.write("question: \(question.chosen == nil ? "no calendar event" : "event #\(index + 1)") chosen")
        context.prompts.updateQuestion(title: question.chosen?.title, detail: questionDetail(question.chosen))
    }

    func questionDetail(_ event: MeetingCalendar.Event?) -> String {
        guard let event else { return L10n.text("Nothing is recorded until you press Record.") }
        let people = event.participants.count
        return "\(Self.time(event.start))–\(Self.time(event.end))"
            + (people > 0 ? L10n.text(" · %lld participants", people) : "")
    }

    func takeQuestionEvent(app: String?) -> (event: MeetingCalendar.Event?, dismissed: Set<String>) {
        defer { question = EventQuestion() }
        if question.picked { return (question.chosen, question.dismissed) }
        return (question.chosen ?? context.currentEvent(app: app), [])
    }

    var recordingEvents: [MeetingCalendar.Event] {
        guard context.recorder.recording, !stopping, let start = context.machine.recordingStart else { return [] }
        return EventChoice.distinct(context.candidateEvents(app: context.machine.app, since: start), id: \.id)
    }

    var recordingEventID: String? { context.machine.recordingEvent?.id }

    func reassign(to event: MeetingCalendar.Event?) {
        guard context.recorder.recording, !stopping, !starting, let folder = context.recorder.folder else { return }
        let start = Archive.start(folder) ?? context.machine.recordingStart ?? Date()
        let title = event?.title ?? EventChoice.untitled(app: context.machine.app, start: start, time: Self.time)
        let payload = EventPayload(json: event?.json)
        Task { @MainActor in
            do {
                try await MeetingLock.inBackground {
                    try Archive.reassign(folder, title: title, event: payload.json)
                }
            } catch {
                context.fail(L10n.phrase("I could not change the event: %@", PhraseArgument(error)))
                return
            }
            guard context.recorder.recording, context.recorder.folder == folder, !stopping else { return }
            Log.write("record: event changed to \(event == nil ? "none" : "a calendar event") by hand")
            currentTitle = title
            context.machine.changeRecordingEvent(event?.reference)
            context.notebook.eventChanged(folder: folder, title: title)
            if let event {
                BriefLauncher(context: context).launch(for: event, folder: folder)
            } else {
                context.notebook.controller.briefSuperseded(folder)
            }
            context.onChange()
        }
    }
}
