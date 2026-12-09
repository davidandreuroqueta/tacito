import Foundation

public struct RestartThrottle: Sendable {
    public static let window: Double = 60
    public let limit: Int
    public let pause: Double
    private var restarts: [Double] = []

    public init(limit: Int, pause: Double) {
        self.limit = limit
        self.pause = pause
    }

    public func recent(now: Double) -> Int { restarts.filter { now - $0 < RestartThrottle.window }.count }

    public mutating func wait(for delay: Double, now: Double) -> Double {
        restarts = restarts.filter { now - $0 < RestartThrottle.window }
        return restarts.count >= limit ? max(delay, pause) : delay
    }

    public mutating func restarted(at now: Double) { restarts.append(now) }
}
