import Foundation

public struct RateMeter: Sendable {
    public enum Verdict: Equatable, Sendable {
        case correct
        case fix(Double)
        case suspicious(Double)
    }

    public static let standard: [Double] = [
        8_000, 11_025, 12_000, 16_000, 22_050, 24_000, 32_000, 44_100, 48_000,
        88_200, 96_000, 176_400, 192_000,
    ]

    public let declared: Double
    public var window: Double
    public var minBlocks: Int
    public var gap: Double
    public var margin: Double

    private var windowStart: Double?
    private var lastBlockTime: Double = 0
    private var samples: Int64 = 0
    private var blocks = 0
    public private(set) var verdict: Verdict?

    public init(declared: Double, window: Double = 2.5, minBlocks: Int = 15, gap: Double = 0.5, margin: Double = 0.04) {
        self.declared = declared
        self.window = window
        self.minBlocks = minBlocks
        self.gap = gap
        self.margin = margin
    }

    public mutating func record(at time: Double, samples count: Int) -> Verdict? {
        guard verdict == nil, count > 0 else { return nil }
        if let windowStart, time - lastBlockTime <= gap, time >= lastBlockTime {
            let elapsed = time - windowStart
            if elapsed >= window, blocks >= minBlocks {
                let judged = RateMeter.judge(measured: Double(samples) / elapsed, declared: declared, margin: margin)
                verdict = judged
                return judged
            }
        } else {
            windowStart = time
            samples = 0
            blocks = 0
        }
        samples += Int64(count)
        blocks += 1
        lastBlockTime = time
        return nil
    }

    public static func judge(measured: Double, declared: Double, margin: Double = 0.04) -> Verdict {
        if abs(measured / declared - 1) <= margin { return .correct }
        if let nearest = standard.min(by: { abs($0 - measured) < abs($1 - measured) }),
            abs(measured / nearest - 1) <= margin
        {
            return .fix(nearest)
        }
        return .suspicious(measured)
    }
}

public struct FillWatcher: Sendable {
    public var window: Double
    public var threshold: Double
    public var minInsertions: Int
    private var windowStart: Double?
    private var silence: Double = 0
    private var insertions = 0

    public init(window: Double = 10, threshold: Double = 0.3, minInsertions: Int = 8) {
        self.window = window
        self.threshold = threshold
        self.minInsertions = minInsertions
    }

    public mutating func record(at time: Double, silence inserted: Double) -> Double? {
        if windowStart == nil { windowStart = time }
        if inserted > 0 {
            silence += inserted
            insertions += 1
        }
        let elapsed = time - windowStart!
        guard elapsed >= window else { return nil }
        let proportion = silence / elapsed
        let alarm = proportion > threshold && insertions >= minInsertions
        windowStart = time
        silence = 0
        insertions = 0
        return alarm ? proportion : nil
    }
}

public struct Debouncer: Sendable {
    public var window: Double
    public var free: Int
    public var normal: Double
    public var max: Double
    private var times: [Double] = []

    public init(window: Double = 15, free: Int = 3, normal: Double = 0.3, max: Double = 8) {
        self.window = window
        self.free = free
        self.normal = normal
        self.max = max
    }

    public mutating func trigger(now: Double) -> (delay: Double, notify: Bool) {
        times = times.filter { now - $0 < window } + [now]
        let count = times.count
        if count <= free { return (normal, true) }
        return (Swift.min(max, pow(2, Double(count - free - 1))), count == free + 1)
    }

    public var recent: Int { times.count }
}

public func retryDelay(_ attempt: Int, cap: Double = 30) -> Double {
    min(cap, 0.5 * pow(2, Double(Swift.max(1, attempt) - 1)))
}
