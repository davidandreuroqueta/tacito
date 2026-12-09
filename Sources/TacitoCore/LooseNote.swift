import Foundation

public enum LooseNote {
    public static let joinWindow: Double = 15 * 60

    public enum Closing: Equatable, Sendable { case deleteEmpty, announceChange, keep }

    public static func joinsRecording(loose: Bool, hasContent: Bool, noteStart: Date, recordingStart: Date) -> Bool {
        loose && hasContent && recordingStart.timeIntervalSince(noteStart) < joinWindow
    }

    public static func closing(loose: Bool, hasContent: Bool, changed: Bool) -> Closing {
        if loose && !hasContent { return .deleteEmpty }
        return changed ? .announceChange : .keep
    }
}
