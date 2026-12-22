import Foundation

public struct CaptureRecovery: Sendable {
    public struct Attempt: Equatable, Sendable {
        public let number: Int
        public let wait: Double
    }

    public enum Health: Equatable, Sendable {
        case steady
        case stalled
        case missing(for: Int)
        case hearing(missingFor: Int?)
    }

    public static let reportsMissingAfter: Double = 15

    public private(set) var retries = 0
    public private(set) var isPending = false
    public private(set) var isOver = false
    private let silence: Double
    private let longestRetry: Double
    private var throttle: RestartThrottle
    private var lastAttempt = 0
    private var startedAt: Double?
    private var hears = false
    private var missingSince: Double?

    public init(silence: Double, longestRetry: Double, throttle: RestartThrottle) {
        self.silence = silence
        self.longestRetry = longestRetry
        self.throttle = throttle
    }

    public mutating func schedule(after delay: Double = 0.3, now: Double) -> Attempt? {
        guard !isOver else { return nil }
        lastAttempt += 1
        isPending = true
        return Attempt(number: lastAttempt, wait: throttle.wait(for: delay, now: now))
    }

    public func isCurrent(_ attempt: Attempt) -> Bool { !isOver && attempt.number == lastAttempt }

    public mutating func begins(_ attempt: Attempt, now: Double) -> Bool {
        guard isCurrent(attempt) else { return false }
        throttle.restarted(at: now)
        startedAt = nil
        return true
    }

    public mutating func started(now: Double) {
        startedAt = now
        hears = false
        isPending = false
    }

    public mutating func failed() -> Double {
        retries += 1
        return retryDelay(retries, cap: longestRetry)
    }

    public mutating func end() { isOver = true }

    public mutating func health(lastBlock: Double, now: Double) -> Health {
        guard !isOver else { return .steady }
        if let startedAt, !hears, lastBlock > startedAt { return heard(now: now) }
        if missingSince == nil, now - lastBlock > CaptureRecovery.reportsMissingAfter {
            missingSince = lastBlock
            return .missing(for: Int(now - lastBlock))
        }
        guard !isPending, now - max(lastBlock, startedAt ?? lastBlock) > silence else { return .steady }
        if !hears { retries += 1 }
        return .stalled
    }

    private mutating func heard(now: Double) -> Health {
        let missing = missingSince.map { Int(now - $0) }
        hears = true
        retries = 0
        missingSince = nil
        return .hearing(missingFor: missing)
    }
}
