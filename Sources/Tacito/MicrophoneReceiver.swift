import AVFoundation
import Foundation
import TacitoSystem

final class MicrophoneReceiver: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let track: WAVTrack
    private var reportedUnreadableFormat = false
    init(track: WAVTrack) { self.track = track }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        if !track.receive(sampleBuffer) { reportUnreadableFormat(sampleBuffer) }
    }

    private func reportUnreadableFormat(_ sampleBuffer: CMSampleBuffer) {
        guard !reportedUnreadableFormat else { return }
        reportedUnreadableFormat = true
        let description = CMSampleBufferGetFormatDescription(sampleBuffer)
        let stream = description.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }
        Log.write(
            "mic: skipping blocks in a format the app cannot read (\(stream?.mChannelsPerFrame ?? 0) channels, \(stream?.mSampleRate ?? 0) Hz)"
        )
    }
}
