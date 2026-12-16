import AppKit
import ServiceManagement
import TacitoCore
import TacitoSystem

extension AppDelegate {
    @objc func showMainWindow() { showWindow(reason: .menu) }
    @objc func focusSearch() {
        showWindow(reason: .menu)
        main.model.searchRequest += 1
    }
    @objc func toggleAssistant() {
        showWindow(reason: .menu)
        main.model.assistantOpen.toggle()
    }
    @objc func showSection(_ item: NSMenuItem) {
        guard MainSection.allCases.indices.contains(item.tag) else { return }
        showWindow(reason: .menu)
        main.model.section = MainSection.allCases[item.tag]
    }
    @objc func recordDetectedMeeting() { recording.record(app: context.machine.app) }
    @objc func recordInTheOtherMode() {
        recording.record(app: context.machine.app, withScreen: !Preferences.withScreen)
    }
    @objc func recordAudioOnly() { recording.record(app: context.machine.app, withScreen: false) }
    @objc func recordWithScreen() {
        requestScreenPermission()
        recording.record(app: context.machine.app, withScreen: true)
    }
    @objc func ignoreDetectedMeeting() {
        context.prompts.removeQuestion()
        recording.ignore()
    }
    @objc func chooseQuestionEvent(_ item: NSMenuItem) {
        recording.chooseQuestionEvent(item.tag)
        context.prompts.selectQuestionChoice(item.tag)
    }
    @objc func changeRecordingEvent(_ item: NSMenuItem) {
        recording.reassign(to: item.representedObject as? MeetingCalendar.Event)
    }
    @objc func stopRecording() { recording.stopByHand(discard: false) }
    @objc func discardRecording() { recording.stopByHand(discard: true) }
    @objc func showNotes() { notes.show() }
    @objc func newNote() { notes.newNote() }
    @objc func showSearch() { searchWindow.show() }
    @objc func openRecentMeeting(_ item: NSMenuItem) {
        guard let folder = item.representedObject as? String else { return }
        workspace.open(folder)
        showWindow(reason: .menu)
    }
    @objc func openMeetingsFolder() { context.openFolder() }
    @objc func transcribePending() { context.pipeline.retryPending() }
    @objc func togglePause() {
        context.pausedUntil = context.pausedUntil == nil ? Date().addingTimeInterval(3600) : nil
        repaint()
    }
    @objc func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch { context.fail(L10n.phrase("Login: %@", PhraseArgument(error))) }
    }
    @objc func showPermissions() {
        if !context.recorder.recording { permissions.request() }
        showWindow(reason: .permissions)
    }
    @objc func editConfiguration() {
        let path = ConfigFiles.readable(Config.path, legacy: Config.legacyPath)
        if !FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.createDirectory(
                atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? encoder.encode(Config.default).write(to: URL(fileURLWithPath: path))
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
    @objc func showLog() { NSWorkspace.shared.open(URL(fileURLWithPath: Log.path)) }
    @objc func quit() { NSApp.terminate(nil) }

    func search(_ query: String) {
        let model = main.model
        guard !query.isEmpty else {
            model.results = nil
            return
        }
        model.searching = true
        model.searchError = ""
        context.commands.search(query) { found in
            model.searching = false
            guard model.searchQuery.trimmingCharacters(in: .whitespaces) == query else { return }
            switch found {
            case .success(let meetings): model.results = meetings
            case .failure(let failure):
                model.results = []
                model.searchError = L10n.text("The search failed: %@", failure.message)
            }
        }
    }
}
