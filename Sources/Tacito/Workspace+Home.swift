import AppKit
import Foundation
import TacitoCore
import TacitoSystem

extension Workspace {
    func refreshConnections() {
        context.commands.decoded(
            ConnectionsResponse.self, "connections", Connections.arguments, queue: .read, timeout: 20
        ) { [main] result in
            if case .success(let response) = result, response != main.connections { main.connections = response }
        }
    }

    func endSession(_ id: String) {
        context.commands.decoded(
            SessionEnded.self, "ask --end-session", Assistant.endSession(id), queue: .ask, timeout: 20
        ) { _ in }
    }

    func refreshUpcoming() {
        let config = context.config
        guard config.useCalendar, context.calendar.allowed else {
            if !main.upcoming.isEmpty { main.upcoming = [] }
            return
        }
        let now = Date()
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        var seen = Set<String>()
        let events =
            (context.calendar.dayEvents(now, ignored: config.ignoredCalendars)
            + context.calendar.dayEvents(tomorrow, ignored: config.ignoredCalendars))
            .filter { $0.end > now && seen.insert("\($0.title)|\($0.start.timeIntervalSince1970)").inserted }
            .sorted { $0.start < $1.start }
        let upcoming = Array(events.prefix(8))
        if upcoming != main.upcoming { main.upcoming = upcoming }
    }

    func copyRecordingNotice() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            L10n.text(
                "Heads-up: I am recording this meeting with Tácito to take notes. The recording and the transcript stay on my Mac."
            ), forType: .string)
        Log.write("recording notice copied")
    }
}
