import AppKit
import TacitoCore

extension AppDelegate {
    func connectPrompts() {
        let prompts = context.prompts
        prompts.onRecord = { [weak self] withScreen, source in
            guard let self else { return }
            Preferences.withScreen = withScreen
            if withScreen { self.requestScreenPermission() }
            self.repaint()
            self.recording.record(app: self.context.machine.app, withScreen: withScreen, source: source)
        }
        prompts.onIgnore = { [weak self] in self?.recording.ignore() }
        prompts.onChoose = { [weak self] index in self?.recording.chooseQuestionEvent(index) }
        prompts.onOpen = { NSWorkspace.shared.open(URL(fileURLWithPath: $0)) }
        prompts.prepare()
    }

    func connectNotebook() {
        let notebook = context.notebook
        notebook.onChanged = { [weak self] folder in self?.notes.notesChanged(folder) }
        notebook.onEmptyLooseNote = { [weak self] folder in self?.notes.deleteEmptyNote(folder) }
        notebook.live = context.live
        notebook.showTranscript = Preferences.showLiveTranscript
        notebook.controller.commands = context.commands
        notebook.controller.me = context.config.me
    }

    func connectSettings() {
        settings.pluginsChanged = { [weak self] in self?.plugins.refresh() }
        settings.configChanged = { [weak self] in
            self?.context.reloadConfig()
            self?.repaint()
        }
    }
}
