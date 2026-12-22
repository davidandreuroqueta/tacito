import CoreMedia
import TacitoSystem

extension WAVTrack {
    func receive(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard let buffer = SampleBufferPCM.buffer(from: sampleBuffer) else { return false }
        let stamp = sampleBuffer.presentationTimeStamp
        let start =
            stamp.isValid ? stamp.seconds : Clock.now - Double(buffer.frameLength) / buffer.format.sampleRate
        receive(buffer, at: start)
        return true
    }
}
