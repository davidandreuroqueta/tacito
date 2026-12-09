import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit
import TacitoCore
import TacitoSystem

final class ScreenCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let url: URL
    private let origin: Double
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private let queue = DispatchQueue(label: "tacito.screen")
    private var offset: Double?
    private var frames = 0
    private(set) var captureDescription = Phrase(verbatim: "")
    private let cutOffLock = NSLock()
    private var cutOffFlag = false
    private var cutOff: Bool {
        get { cutOffLock.withLock { cutOffFlag } }
        set { cutOffLock.withLock { cutOffFlag = newValue } }
    }
    var onWarning: ((Phrase) -> Void)?

    init(url: URL, origin: Double) {
        self.url = url
        self.origin = origin
    }

    func start(bundles: [String]) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let meetingWindows = content.windows.filter { window in
            guard let bundle = window.owningApplication?.bundleIdentifier.lowercased(), window.isOnScreen,
                window.frame.width > 200, window.frame.height > 150
            else { return false }
            return bundles.contains { bundle.hasPrefix($0.lowercased()) }
        }
        let screens = content.displays
        guard
            let screenIndex = ScreenRules.choose(
                windows: meetingWindows.map(\.frame), screens: screens.map(\.frame))
        else {
            throw CA.error(-30, L10n.phrase("there are no screens"))
        }
        let screen = screens[screenIndex]
        let own = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: screen, excludingApplications: own, exceptingWindows: [])
        let scale = Double(filter.pointPixelScale)
        let (width, height) = ScreenRules.size(
            width: Int(Double(screen.width) * scale),
            height: Int(Double(screen.height) * scale))
        try makeWriter(width: width, height: height)
        try await startStream(filter: filter, width: width, height: height)
        let app =
            meetingWindows.first?.owningApplication.map { Phrase(verbatim: $0.applicationName) }
            ?? L10n.phrase("no meeting window")
        captureDescription = L10n.phrase(
            "screen %lld of %lld (%@) · %lld×%lld · HEVC %d fps", screenIndex + 1, screens.count, app.argument, width,
            height,
            ScreenRules.fps)
        Log.write("screen: recording " + captureDescription.english)
    }

    private func makeWriter(width: Int, height: Int) throws {
        let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mp4)
        assetWriter.movieFragmentInterval = CMTime(seconds: 10, preferredTimescale: 600)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: ScreenRules.bitrate(width: width, height: height),
                AVVideoExpectedSourceFrameRateKey: ScreenRules.fps,
                AVVideoMaxKeyFrameIntervalKey: Int(ScreenRules.fps) * 10,
            ],
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoInput.expectsMediaDataInRealTime = true
        guard assetWriter.canAdd(videoInput) else {
            throw CA.error(-31, L10n.phrase("the HEVC encoder does not accept %lld×%lld", width, height))
        }
        assetWriter.add(videoInput)
        writer = assetWriter
        input = videoInput
    }

    private func startStream(filter: SCContentFilter, width: Int, height: Int) async throws {
        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: ScreenRules.fps)
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.showsCursor = true
        configuration.capturesAudio = false
        configuration.queueDepth = 6
        let newStream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await newStream.startCapture()
        stream = newStream
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, let writer, let input,
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let rawStatus = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: rawStatus) == .complete
        else { return }
        let timestamp = sampleBuffer.presentationTimeStamp
        if writer.status == .unknown {
            guard writer.startWriting() else {
                onWarning?(
                    L10n.phrase(
                        "Screen recording does not start: %@",
                        writer.error.map(PhraseArgument.init) ?? Phrase.unknown.argument))
                return
            }
            writer.startSession(atSourceTime: timestamp)
            offset = max(0, timestamp.seconds - origin)
        }
        guard writer.status == .writing, input.isReadyForMoreMediaData else { return }
        if input.append(sampleBuffer) { frames += 1 }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        cutOff = true
        onWarning?(L10n.phrase("Screen recording was cut off: %@. The audio continues.", PhraseArgument(error)))
    }

    func stop() async -> [String: Any]? {
        if let stream, !cutOff { try? await stream.stopCapture() }
        stream = nil
        let endTime = CMClockGetTime(CMClockGetHostTimeClock())
        let (finishing, written, start) = queue.sync { () -> (AVAssetWriter?, Int, Double?) in
            guard let writer, writer.status == .writing else { return (writer, frames, offset) }
            writer.endSession(atSourceTime: endTime)
            input?.markAsFinished()
            return (writer, frames, offset)
        }
        guard let finishing, finishing.status == .writing else {
            try? FileManager.default.removeItem(at: url)
            Log.write("screen: no frames; no video left")
            return nil
        }
        await finishing.finishWriting()
        writer = nil
        input = nil
        let megabytes = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0) / 1_048_576
        Log.write("screen: \(written) frames, \(megabytes) MB → \(url.lastPathComponent)")
        return MeetingMeta.screen(
            file: url.lastPathComponent, offset: start ?? 0, frames: written,
            source: captureDescription.text, megabytes: megabytes)
    }
}
