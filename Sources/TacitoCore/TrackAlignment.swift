import Foundation

public struct TrackAligner: Sendable {
    public let origin: Double
    public let sampleRate: Double
    public private(set) var written: Int64 = 0
    public var tolerance: Double
    public var fine: Double
    public var fineStep: Int64

    public init(origin: Double, sampleRate: Double, tolerance: Double = 0.08, fine: Double = 0.005, fineStep: Int64 = 8)
    {
        self.origin = origin
        self.sampleRate = sampleRate
        self.tolerance = tolerance
        self.fine = fine
        self.fineStep = fineStep
    }

    public enum Adjustment: Equatable, Sendable {
        case none
        case silence(Int64)
        case discard(Int64)
    }

    public func adjustment(forBlockAt time: Double) -> Adjustment {
        let expected = Int64(((time - origin) * sampleRate).rounded())
        let drift = expected - written
        let toleranceSamples = Int64(tolerance * sampleRate)
        let fineLimit = Int64(fine * sampleRate)
        if drift > toleranceSamples { return .silence(drift) }
        if drift < -toleranceSamples { return .discard(-drift) }
        if drift > fineLimit { return .silence(min(drift, fineStep)) }
        if drift < -fineLimit { return .discard(min(-drift, fineStep)) }
        return .none
    }

    public mutating func record(_ samples: Int64) { written += samples }

    public mutating func resume(from position: Int64) { written = position }

    public var seconds: Double { Double(written) / sampleRate }
}
