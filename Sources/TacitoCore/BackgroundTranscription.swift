import Foundation

public struct BackgroundTranscription: Equatable, Sendable {
    public var interval: Double
    public private(set) var last: Date?
    public private(set) var inProgress = false
    public private(set) var folder: String?

    public init(interval: Double = Live.backgroundInterval) { self.interval = interval }

    public enum Decision: Equatable, Sendable { case wait, measureMemory }

    public mutating func review(now: Date, recording: Bool, folder: String?, enabled: Bool) -> Decision {
        guard enabled, recording, let folder else { return .wait }
        if folder != self.folder {
            self.folder = folder
            last = now
            return .wait
        }
        guard !inProgress else { return .wait }
        if let last, now.timeIntervalSince(last) < interval { return .wait }
        inProgress = true
        return .measureMemory
    }

    public mutating func decide(now: Date, freeMemory: Int?) -> Bool {
        last = now
        guard let freeMemory, freeMemory >= Live.minFreeMemory else {
            inProgress = false
            return false
        }
        return true
    }

    public mutating func finished(now: Date) {
        inProgress = false
        last = now
    }
}
