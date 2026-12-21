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
        if fresh || model.project == nil {
            model.project = ProjectState(
                decision: decision, names: ProjectStore.names(base: folder.deletingLastPathComponent()))
        } else if model.project?.decision != decision {
            model.project?.decision = decision
            model.project?.reason = nil
        }
    }
}
