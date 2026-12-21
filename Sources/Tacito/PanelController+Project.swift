import Foundation
import TacitoCore
import TacitoSystem

extension PanelController {
    func loadProject(_ folder: URL, meta: [String: Any], fresh: Bool) {
        guard (meta["kind"] as? String) != MeetingMeta.Kind.notes.rawValue else {
            model.project = nil
            return
        }
        let decision = MeetingProject.decision(meta)
        guard fresh || model.project == nil else {
            if model.project?.decision != decision {
                model.project?.decision = decision
                model.project?.reason = nil
            }
            return
        }
        model.project = ProjectState(decision: decision, names: model.project?.names ?? [])
        let base = folder.deletingLastPathComponent()
        Task { [weak self] in
            let names = await Task.detached(priority: .utility) { ProjectStore.names(base: base) }.value
            guard let self, self.folder == folder else { return }
            self.model.project?.names = names
        }
    }
}
