import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit
import TacitoCore
import TacitoSystem

final class SCKCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let track: WAVTrack
    private let bundles: [String]
    private var stream: SCStream?
    var onWarning: ((Phrase) -> Void)?

    init(track: WAVTrack, bundles: [String]) {
        self.track = track
        self.bundles = bundles
    }

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let screen = content.displays.first else { throw CA.error(-10, L10n.phrase("no screen")) }
        let apps = content.applications.filter { app in
            bundles.contains { app.bundleIdentifier.lowercased().hasPrefix($0.lowercased()) }
        }
        guard !apps.isEmpty else { throw CA.error(-11, L10n.phrase("the meeting app is not open")) }
        let filter = SCContentFilter(display: screen, including: apps, exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 1
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let newStream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try newStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: DispatchQueue(label: "tacito.sck"))
        try await newStream.startCapture()
        stream = newStream
        Log.write("system (SCK): capturing \(apps.map { $0.bundleIdentifier })")
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, let description = sampleBuffer.formatDescription,
            var streamDescription = description.audioStreamBasicDescription,
            let format = AVAudioFormat(streamDescription: &streamDescription)
        else { return }
        let frames = AVAudioFrameCount(sampleBuffer.numSamples)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList)
        guard status == noErr else { return }
        let timestamp = sampleBuffer.presentationTimeStamp
        let start = timestamp.isValid ? timestamp.seconds : Clock.now - Double(frames) / format.sampleRate
        track.receive(buffer, at: start)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onWarning?(L10n.phrase("The meeting audio (ScreenCaptureKit) was cut off: %@", PhraseArgument(error)))
    }

    func stop() async {
        if let stream { try? await stream.stopCapture() }
        stream = nil
    }
}
