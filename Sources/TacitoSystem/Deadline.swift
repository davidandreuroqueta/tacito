import Foundation

public enum Deadline {
    public enum Outcome: Equatable, Sendable { case finished, timedOut }

    public static let quit: Double = 15

    public static func quitLine(_ outcome: Outcome) -> String {
        switch outcome {
        case .finished: return "quit: recording closed, it is transcribed on the next launch"
        case .timedOut: return "quit: the recording did not close in \(Int(quit)) s; quitting, the pipeline closes it"
        }
    }

    public static func race(
        seconds: Double, _ work: @escaping @Sendable () async -> Void
    ) async -> Outcome {
        let first = FirstAnswer()
        return await withCheckedContinuation { continuation in
            Task {
                await work()
                if first.claim() { continuation.resume(returning: .finished) }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if first.claim() { continuation.resume(returning: .timedOut) }
            }
        }
    }
}

private final class FirstAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var answered = false

    func claim() -> Bool {
        lock.withLock {
            defer { answered = true }
            return !answered
        }
    }
}
