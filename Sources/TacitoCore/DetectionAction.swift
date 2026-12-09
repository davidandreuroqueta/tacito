import Foundation

public enum DetectionAction: Equatable, Sendable {
    case ask(app: String)
    case withdrawPrompt
    case stop(reason: StopReason)
}

public enum StopReason: String, Equatable, Sendable, CustomStringConvertible {
    case meetingEnded = "the meeting has ended"
    case maxDuration = "the maximum duration was reached"
    case meetingChanged = "another meeting has started"
    case byHand = "stopped by hand"
    case discarded = "discarded"

    public var description: String {
        switch self {
        case .meetingEnded: return L10n.text("the meeting has ended")
        case .maxDuration: return L10n.text("the maximum duration was reached")
        case .meetingChanged: return L10n.text("another meeting has started")
        case .byHand: return L10n.text("stopped by hand")
        case .discarded: return L10n.text("discarded")
        }
    }
}
