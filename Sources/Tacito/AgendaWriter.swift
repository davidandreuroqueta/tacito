import Foundation
import TacitoCore
import TacitoSystem

@MainActor
struct AgendaWriter {
    let context: AppContext

    func write(force: Bool) {
        let config = context.config
        guard config.useCalendar, context.calendar.allowed else { return }
        let now = Date()
        guard force || Agenda.isDue(lastDay: Preferences.agendaWritten, now: now, timeZone: .current) else { return }
        let agenda = Agenda.build(
            context.calendar.dayEvents(now, ignored: config.ignoredCalendars), now: now, timeZone: .current)
        guard let data = Agenda.data(agenda) else {
            Log.write("agenda: too large, not writing it")
            Preferences.agendaWritten = agenda.date
            return
        }
        let url = URL(fileURLWithPath: Agenda.path)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            Preferences.agendaWritten = agenda.date
            Log.write("agenda: \(agenda.events.count) events of today in today-agenda.json")
        } catch {
            Log.write("agenda: cannot write today-agenda.json: \(PhraseArgument.english(of: error))")
        }
    }
}
