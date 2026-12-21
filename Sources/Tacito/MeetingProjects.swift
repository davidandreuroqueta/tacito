import AppKit
import TacitoCore
import TacitoSystem

@MainActor
final class MeetingProjects {
    var me: () -> [String] = { [] }
    var onChanged: (URL, ProjectState) -> Void = { _, _ in }
    var onError: (URL, String) -> Void = { _, _ in }

    func guess(_ folder: URL) async -> ProjectState {
        let me = me()
        return await Task.detached(priority: .userInitiated) {
            let base = folder.deletingLastPathComponent()
            if let decided = MeetingProject.decision(Archive.read(folder)), decided.source.weight >= 1 {
                return ProjectState(decision: decided, names: ProjectStore.names(base: base))
            }
            let guess = ProjectStore.guess(folder: folder, base: base, me: me)
            if let decision = guess.decision {
                do {
                    try ProjectStore.assign(decision, to: folder)
                } catch {
                    Log.write("project: not saving the guess: \(PhraseArgument.english(of: error))")
                    return ProjectState(decision: nil, names: guess.ranked)
                }
            }
            Log.write("project: \(guess.level.rawValue) from \(guess.ranked.count) known projects")
            return ProjectState(guess: guess)
        }.value
    }

    func choose(_ folder: URL, _ choice: ProjectChoice) {
        let base = folder.deletingLastPathComponent()
        let newName: String?
        if choice == .new {
            guard let name = askName() else { return }
            newName = name
        } else {
            newName = nil
        }
        Task { [weak self] in
            do {
                let state = try await Task.detached(priority: .userInitiated) {
                    var decision = choice.decision
                    if let newName {
                        decision = ProjectDecision(project: try ProjectStore.add(newName, base: base), source: .you)
                    }
                    guard let decision else { return ProjectState?.none }
                    try ProjectStore.assign(decision, to: folder)
                    return ProjectState(decision: decision, names: ProjectStore.names(base: base))
                }.value
                guard let state else { return }
                Log.write("project: chosen by the user")
                self?.onChanged(folder, state)
            } catch {
                Log.write("project: not saving the choice: \(PhraseArgument.english(of: error))")
                self?.onError(folder, L10n.text("I could not save the project: %@", error.localizedDescription))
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
