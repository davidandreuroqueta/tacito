import Foundation
import TacitoCore

@MainActor
struct BriefLauncher {
    let context: AppContext

    func launch(for event: MeetingCalendar.Event, folder: URL) {
        let brief = BriefEvent(
            title: event.title, start: event.start, end: event.end,
            participants: event.attendees.isEmpty ? event.participants : event.attendees.map { $0.email ?? $0.name })
        let notebook = context.notebook
        let run = notebook.controller.briefLaunched(folder)
        context.commands.brief(brief, folder: folder) { result in
            notebook.controller.briefFinished(folder, run: run, result)
            if notebook.folder == folder { notebook.refresh() }
        }
    }
}
