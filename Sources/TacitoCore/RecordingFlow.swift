import Foundation

public struct RecordRequest: Equatable, Sendable {
    public let app: String?
    public let withScreen: Bool?
    public let source: String

    public init(app: String?, withScreen: Bool? = nil, source: String) {
        self.app = app
        self.withScreen = withScreen
        self.source = source
    }
}

public struct RecordingFlow: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case idle, starting, stopping }

    public enum RecordDecision: Equatable, Sendable { case begin, afterStop, refuse }

    public private(set) var phase: Phase = .idle
    public private(set) var terminating = false
    public private(set) var pending: RecordRequest?

    public init() {}

    public var starting: Bool { phase == .starting }
    public var stopping: Bool { phase == .stopping }

    public func busy(recorderActive: Bool) -> Bool { recorderActive || phase != .idle }

    public mutating func record(_ request: RecordRequest, recorderActive: Bool) -> RecordDecision {
        if terminating { return .refuse }
        if phase == .stopping {
            pending = request
            return .afterStop
        }
        guard phase == .idle, !recorderActive else { return .refuse }
        phase = .starting
        return .begin
    }

    public mutating func startFinished() {
        if phase == .starting { phase = .idle }
    }

    public mutating func stop(recorderActive: Bool) -> Bool {
        guard phase == .starting || (phase == .idle && recorderActive) else { return false }
        phase = .stopping
        return true
    }

    public mutating func stopFinished() -> RecordRequest? {
        phase = .idle
        defer { pending = nil }
        return terminating ? nil : pending
    }

    public mutating func withdrawPending() { pending = nil }

    public mutating func terminate() {
        terminating = true
        pending = nil
    }
}
