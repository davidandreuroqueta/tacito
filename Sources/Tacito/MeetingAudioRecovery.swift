import Foundation
import TacitoCore

protocol MeetingAudioCapture: RecoveringCapture {
    var cutReason: Phrase? { get set }
    var onWarning: ((Phrase) -> Void)? { get }
}

extension MeetingAudioCapture {
    func watchBlocks(stalledReason: Phrase) {
        switch currentHealth() {
        case .steady:
            break
        case .stalled:
            schedule(reason: stalledReason)
        case .missing(let seconds):
            onWarning?(
                L10n.phrase(
                    "Still no meeting audio after %lld s; the others are not being recorded. Retrying on its own",
                    seconds))
        case .hearing:
            if let cutReason { onWarning?(L10n.phrase("Meeting audio re-hooked (%@)", cutReason.argument)) }
            cutReason = nil
        }
    }
}
