import AppKit
import TacitoCore
import TacitoSystem

@MainActor
final class MeetingProjects {
    var me: () -> [String] = { [] }
    var onChanged: (URL, ProjectState) -> Void = { _, _ in }
    var onError: (String) -> Void = { _ in }

    func guess(_ folder: URL) async -> ProjectState {
        let me = me()
        return await Task.detached(priority: .userInitiated) {
            let guess = ProjectStore.guess(folder: folder, base: folder.deletingLastPathComponent(), me: me)
            if let decision = guess.decision {
                do {
                    try ProjectStore.assign(decision, to: folder)
                } catch {
                    Log.write("project: not saving the guess: \(PhraseArgument.english(of: error))")
                }
            }
            Log.write("project: \(guess.level.rawValue) from \(guess.ranked.count) known projects")
            return ProjectState(guess: guess)
        }.value
    }

    func state(_ folder: URL) -> ProjectState {
        ProjectState(
            decision: MeetingProject.decision(Archive.read(folder)),
            names: ProjectStore.names(base: folder.deletingLastPathComponent()))
    }

    func choose(_ folder: URL, _ choice: ProjectChoice) {
        let base = folder.deletingLastPathComponent()
        var decision = choice.decision
        if choice == .new {
            guard let name = askName() else { return }
            do {
                decision = ProjectDecision(project: try ProjectStore.add(name, base: base), source: .you)
            } catch {
                onError(L10n.text("I could not save the project: %@", error.localizedDescription))
                return
            }
        }
        guard let decision else { return }
        Task { [weak self] in
            do {
                let state = try await Task.detached(priority: .userInitiated) {
                    try ProjectStore.assign(decision, to: folder)
                    return ProjectState(decision: decision, names: ProjectStore.names(base: base))
                }.value
                Log.write("project: chosen by the user")
                self?.onChanged(folder, state)
            } catch {
                self?.onError(L10n.text("I could not save the project: %@", error.localizedDescription))
            }
        }
    }

    private func askName() -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.text("New project")
        alert.informativeText = L10n.text("The name the meetings of this project will carry.")
        alert.addButton(withTitle: L10n.text("Create"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = L10n.text("Project name")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return MeetingProject.name(field.stringValue)
    }
}
