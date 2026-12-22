import AppKit
import TacitoCore
import TacitoSystem

extension PanelController {
    func markTask(_ id: Int, _ done: Bool) {
        guard let folder, let commands,
            let index = model.meetingSummary?.tasks.firstIndex(where: { $0.id == id })
        else { return }
        let text = model.meetingSummary?.tasks[index].text ?? ""
        model.meetingSummary?.tasks[index].done = done
        model.busyActions.insert("task-\(id)")
        let arguments = After.taskArguments(folder: folder.path, id: id, text: text, done: done)
        commands.decoded(TaskResponse.self, "task", arguments) { [weak self] result in
            guard let self, self.folder == folder else { return }
            self.model.busyActions.remove("task-\(id)")
            switch result {
            case .success(let response) where response.task.id == id:
                if let updated = self.model.meetingSummary?.tasks.firstIndex(where: { $0.id == id }) {
                    self.model.meetingSummary?.tasks[updated] = response.task
                }
            case .success: self.reloadSummary(folder)
            case .failure(let failure):
                self.reloadSummary(folder)
                self.model.afterError = L10n.text("I could not mark the task: %@", failure.message)
            }
        }
    }

    func sendTasks(_ action: TaskSendAction, _ ids: [Int]) {
        guard let folder, let commands, !ids.isEmpty else { return }
        let shown = model.meetingSummary?.texts(of: ids)
        reloadSummary(folder)
        guard model.meetingSummary?.texts(of: ids) == shown else {
            model.afterError = L10n.text("The summary was just redone. Check the tasks and send them again.")
            return
        }
        let key = ids.count == 1 ? "\(action.key)-\(ids[0])" : action.key
        model.busyActions.insert(key)
        model.afterError = nil
        let arguments = Plugins.taskSendArguments(folder: folder.path, action: action, ids: ids)
        commands.decoded(
            TaskSendResponse.self, "tasks send", arguments, timeout: Plugins.sendTimeout(count: ids.count)
        ) { [weak self] result in
            guard let self, self.folder == folder else { return }
            self.model.busyActions.remove(key)
            self.reloadSummary(folder)
            if case .failure(let failure) = result { self.model.afterError = "\(action.label): \(failure.message)" }
        }
    }

    func sendMeeting(_ action: MeetingSendAction) {
        guard let folder, let commands, !model.busyActions.contains(action.key) else { return }
        model.busyActions.insert(action.key)
        model.afterError = nil
        commands.decoded(
            MeetingSendResponse.self, "send", Plugins.meetingSendArguments(folder: folder.path, action: action),
            timeout: PipelineBudget.meetingSend
        ) { [weak self] result in
            guard let self, self.folder == folder else { return }
            self.model.busyActions.remove(action.key)
            self.model.meetingSends = MeetingSends.read(meta: Archive.read(folder))
            if case .failure(let failure) = result { self.model.afterError = "\(action.label): \(failure.message)" }
        }
    }

    func reloadSummary(_ meetingFolder: URL) {
        model.meetingSummary = (try? Data(contentsOf: MeetingFiles.url(After.fileName, in: meetingFolder)))
            .flatMap(After.read)
    }

    func writeEmail() {
        guard let folder, let commands, !model.busyActions.contains("email"), mayReplaceEmail() else { return }
        model.busyActions.insert("email")
        model.afterError = nil
        commands.decoded(EmailDraft.self, "email", After.emailArguments(folder: folder.path)) { [weak self] result in
            guard let self, self.folder == folder else { return }
            self.model.busyActions.remove("email")
            switch result {
            case .success(let draft):
                self.emailStore?.replace(with: draft)
                self.model.email = draft
            case .failure(let failure):
                self.model.afterError = L10n.text("I could not write the draft: %@", failure.message)
            }
        }
    }

    private func mayReplaceEmail() -> Bool {
        guard emailStore?.mayHoldEdits == true else { return true }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.text("Write the email again?")
        alert.informativeText = L10n.text("The new draft replaces this one, with any changes you made to it.")
        alert.addButton(withTitle: L10n.text("Regenerate"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    func loadEmail(_ meetingFolder: URL, attendees: [Attendee]) {
        guard model.email == nil else { return }
        let store = EmailDraftStore(folder: meetingFolder)
        store.onProblem = { [weak self] problem in
            guard let self, self.folder == meetingFolder else { return }
            self.model.afterError = problem.text
        }
        emailStore = store
        guard var draft = store.draft else { return }
        draft.to = After.recipients(attendees, me: me)
        model.email = draft
    }

    func closeEmail() {
        emailStore?.saveNow()
        emailStore = nil
    }

    func copyEmail() {
        guard let draft = model.email else { return }
        emailStore?.saveNow()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(draft.body, forType: .string)
        model.copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.model.copied = false }
    }

    func openOutlook() {
        guard let draft = model.email, let url = Mailto.url(to: draft.to, subject: draft.subject, body: draft.body)
        else { return }
        emailStore?.saveNow()
        guard let outlook = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.Outlook") else {
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: outlook, configuration: NSWorkspace.OpenConfiguration()) {
            [weak self] _, error in
            guard let error else { return }
            let reason = error.localizedDescription
            DispatchQueue.main.async { [weak self] in
                self?.model.afterError = L10n.text("I could not open Outlook: %@", reason)
            }
        }
    }
}
