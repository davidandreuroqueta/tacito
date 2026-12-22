import AppKit
import ServiceManagement
import TacitoCore

@MainActor
struct StatusMenuBuilder {
    let context: AppContext
    let recording: RecordingCoordinator
    let systemAudioProblem: String?
    let target: AppDelegate
    let menu: NSMenu

    func build() {
        menu.removeAllItems()
        add(L10n.text("Open Tácito…"), #selector(AppDelegate.showMainWindow))
        menu.addItem(.separator())
        addStatus()
        menu.addItem(.separator())
        addRecordingActions()
        addNotesActions()
        menu.addItem(.separator())
        addMeetingsActions()
        menu.addItem(.separator())
        addSettingsActions()
        menu.addItem(.separator())
        add(L10n.text("Quit"), #selector(AppDelegate.quit))
    }

    private func info(_ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    @discardableResult
    private func add(
        _ title: String, _ action: Selector?, enabled: Bool = true, payload: Any? = nil, in parent: NSMenu? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target
        item.isEnabled = enabled
        item.representedObject = payload
        (parent ?? menu).addItem(item)
        return item
    }

    private func addStatus() {
        let recorder = context.recorder
        info(stateText())
        if recorder.recording, let remaining = context.countdown {
            info(L10n.text("The meeting seems to be over · stopping in %lld s", Int(remaining.rounded(.up))))
        }
        if recorder.recording {
            let peaks = recorder.peaks
            let sounding = L10n.text("✓ sounding")
            let silent = L10n.text("· silent")
            info(
                L10n.text(
                    "Mic %@ · Meeting %@", peaks.me > 0.01 ? sounding : silent, peaks.others > 0.01 ? sounding : silent)
            )
        }
        if !context.lastIncident.isEmpty { info("↻ " + context.lastIncident) }
        if !context.lastError.isEmpty { info("⚠ " + context.lastError) }
        if let problem = systemAudioProblem { info(L10n.text("⚠ System audio: %@", problem)) }
    }

    private func addRecordingActions() {
        switch context.machine.phase {
        case .recording where context.recorder.recording:
            add(L10n.text("Stop and transcribe"), #selector(AppDelegate.stopRecording))
            add(L10n.text("Discard this recording"), #selector(AppDelegate.discardRecording))
            if context.recorder.recordsScreen { info(L10n.text("Also recording the screen")) }
            addEventMenu(
                L10n.text("Change the event"), events: recording.recordingEvents,
                current: recording.recordingEventID, action: #selector(AppDelegate.changeRecordingEvent(_:)))
        case .asking:
            let screen = Preferences.withScreen
            add(
                L10n.text("Record this meeting") + (screen ? L10n.text(" (audio + screen)") : ""),
                #selector(AppDelegate.recordDetectedMeeting))
            add(
                screen ? L10n.text("Record audio only") : L10n.text("Record with the screen"),
                #selector(AppDelegate.recordInTheOtherMode))
            add(L10n.text("Ignore this meeting"), #selector(AppDelegate.ignoreDetectedMeeting))
            if recording.question.asked {
                addEventMenu(
                    L10n.text("Calendar event"), events: recording.question.events,
                    current: recording.question.chosen?.id, action: #selector(AppDelegate.chooseQuestionEvent(_:)))
            }
        default:
            add(L10n.text("Record now"), #selector(AppDelegate.recordAudioOnly), enabled: recording.canRecord)
            add(
                L10n.text("Record now with the screen"), #selector(AppDelegate.recordWithScreen),
                enabled: recording.canRecord)
        }
    }

    private func addEventMenu(_ title: String, events: [MeetingCalendar.Event], current: String?, action: Selector) {
        let submenu = NSMenu()
        let choices = EventChoice.options(candidates: events.map(\.reference))
        for (index, choice) in choices.enumerated() {
            let item = add(
                choice.label(time: RecordingCoordinator.time), action,
                payload: events.indices.contains(index) ? events[index] : nil, in: submenu)
            item.tag = index
            item.state = choice.reference?.id == current ? .on : .off
        }
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = submenu
        menu.addItem(holder)
    }

    private func addNotesActions() {
        let recordingNow = context.recorder.recording
        let hasNotes = context.notebook.folder != nil
        let title =
            recordingNow
            ? L10n.text("Notes for this meeting") : (hasNotes ? L10n.text("Show the notes") : L10n.text("New note"))
        let notes = add(title, #selector(AppDelegate.showNotes))
        notes.keyEquivalent = "n"
        notes.keyEquivalentModifierMask = [.command, .option]
        if !recordingNow && hasNotes { add(L10n.text("New note"), #selector(AppDelegate.newNote)) }
    }

    private func addMeetingsActions() {
        add(L10n.text("Search meetings…"), #selector(AppDelegate.showSearch))
        let recent = NSMenu()
        if context.recent.isEmpty { add(L10n.text("(none yet)"), nil, enabled: false, in: recent) }
        for meeting in context.recent.prefix(8) {
            add(
                "\(meeting.date.prefix(16)) · \(meeting.title)", #selector(AppDelegate.openRecentMeeting(_:)),
                payload: meeting.folder, in: recent)
        }
        let holder = NSMenuItem(title: L10n.text("Recent meetings"), action: nil, keyEquivalent: "")
        holder.submenu = recent
        menu.addItem(holder)
        add(L10n.text("Open meetings folder"), #selector(AppDelegate.openMeetingsFolder))
        add(L10n.text("Import a meeting from the phone…"), #selector(AppDelegate.chooseMeetingsToImport))
        if context.pipeline.busy {
            info(L10n.text("Transcribing… (%lld in the queue)", context.pipeline.pendingCount))
        }
        add(L10n.text("Transcribe pending"), #selector(AppDelegate.transcribePending))
    }

    private func addSettingsActions() {
        add(
            context.pausedUntil == nil ? L10n.text("Pause detection for 1 h") : L10n.text("Resume detection"),
            #selector(AppDelegate.togglePause))
        let login = add(L10n.text("Open at login"), #selector(AppDelegate.toggleLoginItem), enabled: Prompts.inApp)
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        add(L10n.text("Permissions…"), #selector(AppDelegate.showPermissions))
        add(L10n.text("Edit configuration…"), #selector(AppDelegate.editConfiguration))
        add(L10n.text("View log"), #selector(AppDelegate.showLog))
    }

    private func stateText() -> String {
        let app = context.machine.app ?? "?"
        if context.recorder.recording { return L10n.text("Recording: %@", recording.currentTitle) }
        switch context.machine.phase {
        case .asking: return L10n.text("Meeting detected in %@: record?", app)
        case .ignored: return L10n.text("Meeting ignored (%@)", app)
        case .candidate: return L10n.text("Possible meeting in %@…", app)
        default:
            guard let until = context.pausedUntil else { return L10n.text("Waiting for meetings") }
            return L10n.text("Detection paused until %@", until.formatted(date: .omitted, time: .shortened))
        }
    }
}
