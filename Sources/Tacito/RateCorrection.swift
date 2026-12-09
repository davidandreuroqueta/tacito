import AVFoundation
import Foundation
import TacitoCore
import TacitoSystem

final class RateCorrection {
    var onWarning: ((Phrase) -> Void)?
    private let trackName: String
    private var meter: RateMeter?
    private var measuredFormat: AVAudioFormat?
    private(set) var actualSampleRate: Double?
    private var held: [(AVAudioPCMBuffer, Double)] = []

    init(trackName: String) { self.trackName = trackName }

    func forget() { measuredFormat = nil }

    func flush(into write: (AVAudioPCMBuffer, Double) -> Void) {
        let blocks = held
        held = []
        for (buffer, time) in blocks { write(buffer, time) }
    }

    func corrected(_ original: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let rate = actualSampleRate, measuredFormat == original.format, rate != original.format.sampleRate
        else { return original }
        return original.relabeled(sampleRate: rate)
    }

    func hold(_ buffer: AVAudioPCMBuffer, at time: Double, flush write: (AVAudioPCMBuffer, Double) -> Void) -> Bool {
        if measuredFormat == nil || measuredFormat! != buffer.format {
            flush(into: write)
            measuredFormat = buffer.format
            actualSampleRate = nil
            meter = RateMeter(declared: buffer.format.sampleRate)
        }
        guard var rateMeter = meter, rateMeter.verdict == nil else { return false }
        let verdict = rateMeter.record(at: time, samples: Int(buffer.frameLength))
        meter = rateMeter
        held.append((buffer, time))
        if let verdict {
            decide(verdict, declared: buffer.format.sampleRate)
            flush(into: write)
        } else if time - held[0].1 > 10 {
            Log.write(
                "track \(trackName): no rate measurement in 10 s; writing what was held as \(Int(buffer.format.sampleRate)) Hz"
            )
            flush(into: write)
        }
        return true
    }

    private func decide(_ verdict: RateMeter.Verdict, declared: Double) {
        switch verdict {
        case .correct:
            Log.write("track \(trackName): rate verified \(Int(declared)) Hz")
        case .fix(let rate):
            actualSampleRate = rate
            Log.write(
                "track \(trackName): the source declares \(Int(declared)) Hz but \(Int(rate)) Hz arrive → relabelling")
            onWarning?(
                L10n.phrase(
                    "Rate corrected on track %@: it declared %lld Hz and %lld Hz arrived", trackName, Int(declared),
                    Int(rate)))
        case .suspicious(let rate):
            Log.write(
                "track \(trackName): the source declares \(Int(declared)) Hz and ~\(Int(rate)) Hz arrive (not a standard rate)"
            )
            onWarning?(
                L10n.phrase(
                    "Unusual rate on track %@: it declares %lld Hz and ~%lld Hz arrive; it may sound wrong", trackName,
                    Int(declared), Int(rate)))
        }
    }
}
