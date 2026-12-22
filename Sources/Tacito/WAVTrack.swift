@preconcurrency import AVFoundation
import Foundation
import TacitoCore
import TacitoSystem

final class WAVTrack: @unchecked Sendable {
    static let sampleRate: Double = 48_000
    let url: URL
    let name: String
    private let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: WAVTrack.sampleRate, channels: 1, interleaved: false)!
    private var writer: TrackWriter?
    private let queue: DispatchQueue
    private let converter: MonoConverter
    private let lock = NSLock()
    private var _lastBlock: Double
    private var _peak: Float = 0
    private var _silences: Double = 0
    var lastBlock: Double {
        lock.lock()
        defer { lock.unlock() }
        return _lastBlock
    }
    var peak: Float {
        lock.lock()
        defer { lock.unlock() }
        return _peak
    }
    var insertedSilences: Double {
        lock.lock()
        defer { lock.unlock() }
        return _silences
    }
    private func locked(_ body: () -> Void) {
        lock.lock()
        body()
        lock.unlock()
    }

    var watchSampleRate = false
    var onWarning: ((Phrase) -> Void)? {
        didSet { rateCorrection.onWarning = onWarning }
    }
    private let rateCorrection: RateCorrection
    private var fillWatcher = FillWatcher()
    private var lastFillAlarm = -1e9

    init(url: URL, name: String, origin: Double) throws {
        self.url = url
        self.name = name
        self.queue = DispatchQueue(label: "tacito.track.\(name)", qos: .userInitiated)
        self.converter = MonoConverter(output: format, trackName: name)
        self.rateCorrection = RateCorrection(trackName: name)
        self._lastBlock = origin
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: WAVTrack.sampleRate,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let file = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let writer = TrackWriter(origin: origin, format: format, file: file)
        self.writer = writer
        writer.onDiskChange = { [weak self] change in self?.reportDisk(change) }
    }

    func receive(_ buffer: AVAudioPCMBuffer, at time: Double) {
        queue.async { [weak self] in self?.handle(buffer, at: time) }
    }

    func remeasure() {
        queue.async { [weak self] in
            guard let self, self.watchSampleRate else { return }
            self.flushHeld()
            self.rateCorrection.forget()
        }
    }

    private func handle(_ buffer: AVAudioPCMBuffer, at time: Double) {
        guard writer != nil, buffer.frameLength > 0 else { return }
        let blockEnd = time + Double(buffer.frameLength) / (rateCorrection.actualSampleRate ?? buffer.format.sampleRate)
        locked { _lastBlock = blockEnd }
        if watchSampleRate, rateCorrection.hold(buffer, at: time, flush: writeBlock) { return }
        writeBlock(buffer, at: time)
    }

    private func flushHeld() {
        rateCorrection.flush(into: writeBlock)
    }

    private func writeBlock(_ original: AVAudioPCMBuffer, at time: Double) {
        guard let writer, let buffer = rateCorrection.corrected(original), let mono = converter.convert(buffer)
        else { return }
        updatePeak(mono)
        let fill = writer.add(mono, at: time)
        locked { _silences = writer.insertedSilence }
        if fill > 0.5 { Log.write("track \(name): gap of \(String(format: "%.1f", fill)) s filled with silence") }
        watchFill(at: time, silence: fill)
    }

    private func reportDisk(_ change: TrackWriter.DiskChange) {
        switch change {
        case .failed(let error):
            onWarning?(
                L10n.phrase(
                    "Track %@ is not being saved: the disk is full or cannot be written (%@). Free up some space and it goes on by itself",
                    name, PhraseArgument(error)))
        case .recovered(let lost):
            onWarning?(L10n.phrase("Track %@ is being saved again; %lld s were lost", name, Int(lost.rounded(.up))))
        }
    }

    private func watchFill(at time: Double, silence fill: Double) {
        guard let share = fillWatcher.record(at: time, silence: fill), time - lastFillAlarm > 60 else { return }
        lastFillAlarm = time
        let percent = Int(share * 100)
        Log.write(
            "track \(name): \(percent) % silence inserted in the last 10 s with audio arriving: wrongly declared rate?")
        guard watchSampleRate else { return }
        onWarning?(
            L10n.phrase("Track %@: it is being filled with silence (%lld %%); measuring the rate again", name, percent))
        rateCorrection.forget()
    }

    private func updatePeak(_ buffer: AVAudioPCMBuffer) {
        let blockPeak = buffer.peak
        locked { _peak = max(blockPeak, _peak * 0.9) }
    }

    func close(endTime: Double) -> Double {
        queue.sync {
            flushHeld()
            defer { writer = nil }
            return writer?.finish(at: endTime) ?? 0
        }
    }
}
