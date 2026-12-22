import Foundation

extension Timer {
    @MainActor
    public static func repeatingInEveryMode(
        every interval: TimeInterval, _ action: @escaping @MainActor @Sendable () -> Void
    ) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated { action() } }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
