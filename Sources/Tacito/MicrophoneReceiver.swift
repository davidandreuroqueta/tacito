import AVFoundation
import Foundation

final class MicrophoneReceiver: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let track: WAVTrack
    init(track: WAVTrack) { self.track = track }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
        else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        guard
            CMSampleBufferCopyPCMDataIntoAudioBufferList(
                sampleBuffer, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList) == noErr
        else { return }
        let stamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let start = stamp.isValid ? CMTimeGetSeconds(stamp) : Clock.now - Double(frames) / format.sampleRate
        track.receive(buffer, at: start)
    }
}
