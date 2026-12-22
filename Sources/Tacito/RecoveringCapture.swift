import Foundation
import TacitoCore
import TacitoSystem

protocol RecoveringCapture: AnyObject, Sendable {
    var logName: String { get }
    var track: WAVTrack { get }
    var queue: DispatchQueue { get }
    var recovery: CaptureRecovery { get set }
    func reattach(reason: Phrase, attempt: CaptureRecovery.Attempt)
}

extension RecoveringCapture {
    func schedule(reason: Phrase, delay: Double = 0.3) {
        guard let attempt = recovery.schedule(after: delay, now: Clock.now) else { return }
        if attempt.wait > delay {
            Log.write(
                "\(logName): too many restarts in the last minute; waiting \(Int(attempt.wait)) s (\(reason.english))")
        }
        queue.asyncAfter(deadline: .now() + attempt.wait) { [weak self] in
            guard let self, self.recovery.begins(attempt, now: Clock.now) else { return }
            Log.write("\(self.logName): re-attaching (\(reason.english))")
            self.reattach(reason: reason, attempt: attempt)
        }
    }

    func retry(reason: Phrase, after error: Error) {
        let delay = recovery.failed()
        Log.write("\(logName): retry \(recovery.retries) in \(delay) s (\(PhraseArgument.english(of: error)))")
        schedule(reason: reason, delay: delay)
    }

    func currentHealth() -> CaptureRecovery.Health {
        recovery.health(lastBlock: track.lastBlock, now: Clock.now)
    }
}
