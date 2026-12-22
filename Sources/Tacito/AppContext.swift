import AppKit
import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class AppContext {
    let configStore = ConfigStore()
    var machine: DetectionMachine
    let recorder = Recorder()
    let prompts = Prompts()
    let calendar = MeetingCalendar()
    let notebook = Notebook()
    let projects = MeetingProjects()
    let pipeline: ProcessingQueue
    private(set) lazy var commands = PipelineCommands { [unowned self] in self.pipeline.invocation }
    private(set) lazy var live = LiveProcess { [unowned self] in self.pipeline.invocation }
    private(set) lazy var imports = PhoneImportQueue(
        invocation: { [unowned self] in self.pipeline.invocation },
        problem: { [unowned self] in self.config.pipelineProblem() })
    var pausedUntil: Date?
    var lastError = ""
    var lastIncident = ""
    var recent: [SearchResult] = []
    private(set) var recentVersion = 0
    var countdown: Double?
    var onChange: () -> Void = {}

    init() {
        let config = configStore.current
        machine = DetectionMachine(
            detectAfterSeconds: config.detectAfterSeconds, endAfterSeconds: config.endAfterSeconds,
            maxHours: config.maxHours)
        pipeline = ProcessingQueue(invocation: PipelineInvocation(python: config.python))
        prompts.mode = config.prompt
        pipeline.isBeingRecorded = { [recorder] in recorder.folder == $0 }
        notebook.recordedSeconds = { [recorder] in recorder.folder == $0 ? recorder.seconds : nil }
    }

    var config: Config { configStore.current }

    var backgroundTranscription: Bool {
        Preferences.backgroundTranscription ?? config.live.backgroundTranscription
    }

    func reloadConfig() {
        configStore.reload()
        prompts.mode = config.prompt
        machine.detectAfterSeconds = config.detectAfterSeconds
        machine.endAfterSeconds = config.endAfterSeconds
        machine.maxHours = config.maxHours
        pipeline.invocation = PipelineInvocation(python: config.python)
    }

    func currentEvent(app: String? = nil) -> MeetingCalendar.Event? {
        guard config.useCalendar else { return nil }
        return calendar.currentEvent(
            marginMinutes: config.calendarMarginMin, ignored: config.ignoredCalendars, app: app)
    }

    func candidateEvents(app: String? = nil, since: Date? = nil) -> [MeetingCalendar.Event] {
        guard config.useCalendar else { return [] }
        return calendar.candidates(
            since: since, marginMinutes: config.calendarMarginMin, ignored: config.ignoredCalendars, app: app)
    }

    func fail(_ problem: Phrase) {
        lastError = problem.text
        Log.write("ERROR: " + problem.english)
        prompts.notify("Tácito", problem.text)
        onChange()
    }

    func dismissError() {
        lastError = ""
        onChange()
    }

    func refreshRecent() {
        commands.list(150) { [weak self] listed in
            guard let self else { return }
            switch listed {
            case .success(let meetings):
                self.recent = meetings
                self.recentVersion += 1
            case .failure(let failure):
                self.lastError = L10n.text("I could not read the meetings: %@", failure.message)
            }
            self.onChange()
        }
    }

    func openFolder() { NSWorkspace.shared.open(URL(fileURLWithPath: config.expandedMeetingsDir)) }
}
