import AVFoundation
import Foundation
import TacitoCore
import TacitoSystem

final class MonoConverter {
    private let output: AVAudioFormat
    private let trackName: String
    private var converter: AVAudioConverter?
    private var inputFormat: AVAudioFormat?

    init(output: AVAudioFormat, trackName: String) {
        self.output = output
        self.trackName = trackName
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format.commonFormat == .pcmFormatFloat32, buffer.format.sampleRate == WAVTrack.sampleRate,
            buffer.format.channelCount == 1
        {
            return buffer
        }
        if inputFormat == nil || inputFormat! != buffer.format {
            inputFormat = buffer.format
            converter = AVAudioConverter(from: buffer.format, to: output)
            converter?.downmix = true
            Log.write(
                "track \(trackName): input \(Int(buffer.format.sampleRate)) Hz × \(buffer.format.channelCount) channels"
            )
        }
        guard let converter = converter else { return nil }
        let capacity =
            AVAudioFrameCount(
                (Double(buffer.frameLength) * WAVTrack.sampleRate / buffer.format.sampleRate).rounded(.up)) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return nil }
        var given = false
        var conversionError: NSError?
        let status = converter.convert(to: converted, error: &conversionError) { _, state in
            if given {
                state.pointee = .noDataNow
                return nil
            }
            given = true
            state.pointee = .haveData
            return buffer
        }
        if status == .error {
            Log.write("track \(trackName): conversion error \(conversionError.map(PhraseArgument.english(of:)) ?? "")")
            return nil
        }
        return converted
    }
}
