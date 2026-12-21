import Foundation

public struct MeetingProcessing: Equatable, Sendable {
    public enum Problem: Equatable, Sendable {
        case transcription(String)
        case summary(String)
    }

    public let state: MeetingMeta.State?
    public let problem: Problem?

    public init(meta: [String: Any]) {
        state = (meta["state"] as? String).flatMap(MeetingMeta.State.init)
        if state == .error {
            problem = .transcription(meta["error"] as? String ?? "")
        } else {
            problem = (meta["summary_error"] as? String).map { .summary($0) }
        }
    }

    public var canStartAgain: Bool {
        switch state {
        case .recorded, .transcribed, .summarized, .error: return true
        case .recording, .notes, nil: return false
        }
    }
}
