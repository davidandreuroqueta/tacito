public enum DiscardedRecording: Equatable, Sendable {
    case deleted
    case keptNotes
    case keptOtherFiles

    public var folderRemains: Bool { self != .deleted }

    public var explanation: Phrase {
        switch self {
        case .deleted: return Phrase(verbatim: "")
        case .keptNotes: return L10n.phrase(" Your notes are kept.")
        case .keptOtherFiles: return L10n.phrase(" The audio is gone, but the folder stays because it has other files.")
        }
    }
}
