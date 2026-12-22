import AppKit
import TacitoCore
import TacitoSystem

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
        prompts.onSendMeeting = { [weak self] folder, action in self?.sendMeeting(folder, action) }
        prompts.onProject = { [weak self] folder, choice in
            self?.context.projects.choose(URL(fileURLWithPath: folder), choice)
        }
        prompts.prepare()
        connectProjects()
        connectImports()
    }

    func connectProjects() {
        let projects = context.projects
        projects.me = { [weak self] in [self?.context.config.me].compactMap { $0 } }
        projects.onChanged = { [weak self] folder, state in
            guard let self else { return }
            self.context.prompts.updateProject(state, folder: folder.path)
            if self.context.notebook.folder == folder { self.context.notebook.controller.load(folder, fresh: false) }
            self.workspace.reloadOpened()
            self.context.commands.reindex("notes", ["notes", folder.path], timeout: PipelineBudget.notes) { result in
                if case .failure(let failure) = result { Log.write("project: reindex failed: \(failure.message)") }
            }
        }
        projects.onError = { [weak self] folder, message in
            self?.context.prompts.projectFailed(message, folder: folder.path)
        }
    }

    func connectNotebook() {
        let notebook = context.notebook
        notebook.onChanged = { [weak self] folder in self?.notes.notesChanged(folder) }
        notebook.onEmptyLooseNote = { [weak self] folder in self?.notes.deleteEmptyNote(folder) }
        notebook.live = context.live
        notebook.showTranscript = Preferences.showLiveTranscript
        notebook.controller.commands = context.commands
        notebook.controller.me = context.config.me
        notebook.controller.chooseProject = { [weak self] folder, choice in
            self?.context.projects.choose(folder, choice)
        }
    }

    func connectSettings() {
        settings.pluginsChanged = { [weak self] in self?.plugins.refresh() }
        settings.configChanged = { [weak self] in
            self?.context.reloadConfig()
            self?.repaint()
        }
    }

    func sendMeeting(_ folder: String, _ action: MeetingSendAction) {
        context.commands.decoded(
            MeetingSendResponse.self, "send", Plugins.meetingSendArguments(folder: folder, action: action),
            timeout: PipelineBudget.meetingSend
        ) { [weak self] result in
            guard let self else { return }
            let url = URL(fileURLWithPath: folder)
            if self.context.notebook.folder == url { self.context.notebook.controller.load(url, fresh: false) }
            self.workspace.reloadOpened()
            if case .failure(let failure) = result {
                self.context.prompts.notify(L10n.text("Could not send to %@: %@", action.label, failure.message), "")
            }
        }
    }
}
