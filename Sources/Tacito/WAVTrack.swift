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
    private var file: AVAudioFile?
    private var aligner: TrackAligner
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
        self.aligner = TrackAligner(origin: origin, sampleRate: WAVTrack.sampleRate)
        self.converter = MonoConverter(output: format, trackName: name)
        self.rateCorrection = RateCorrection(trackName: name)
        self._lastBlock = origin
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: WAVTrack.sampleRate,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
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
        guard file != nil, buffer.frameLength > 0 else { return }
        let blockEnd = time + Double(buffer.frameLength) / (rateCorrection.actualSampleRate ?? buffer.format.sampleRate)
        locked { _lastBlock = blockEnd }
        if watchSampleRate, rateCorrection.hold(buffer, at: time, flush: writeBlock) { return }
        writeBlock(buffer, at: time)
    }

    private func flushHeld() {
        rateCorrection.flush(into: writeBlock)
    }

    private func writeBlock(_ original: AVAudioPCMBuffer, at time: Double) {
        guard let buffer = rateCorrection.corrected(original), let mono = converter.convert(buffer) else { return }
        updatePeak(mono)
        let (skip, fill) = align(blockAt: time, frames: mono.frameLength)
        watchFill(at: time, silence: fill)
        writeSkipping(skip, of: mono)
    }

    private func align(blockAt time: Double, frames: AVAudioFrameCount) -> (skip: Int, fill: Double) {
        switch aligner.adjustment(forBlockAt: time) {
        case .none:
            return (0, 0)
        case .silence(let frameCount):
            writeSilence(frameCount)
            let fill = Double(frameCount) / WAVTrack.sampleRate
            locked { _silences += fill }
            if fill > 0.5 {
                Log.write("track \(name): gap of \(String(format: "%.1f", fill)) s filled with silence")
            }
            return (0, fill)
        case .discard(let frameCount):
            return (Int(min(Int64(frames), frameCount)), 0)
        }
    }

    private func watchFill(at time: Double, silence fill: Double) {
        guard let share = fillWatcher.record(at: time, silence: fill), time - lastFillAlarm > 60 else { return }
        lastFillAlarm = time
        let percent = Int(share * 100)
        Log.write(
            "track \(name): \(percent) % silence inserted in the last 10 s with audio arriving: wrongly declared rate?")
        onWarning?(
            L10n.phrase("Track %@: it is being filled with silence (%lld %%); measuring the rate again", name, percent))
        if watchSampleRate { rateCorrection.forget() }
    }

    private func writeSkipping(_ skip: Int, of mono: AVAudioPCMBuffer) {
        let remaining = Int(mono.frameLength) - skip
        guard remaining > 0 else { return }
        if skip > 0 {
            guard let trimmed = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(remaining)) else {
                return
            }
            trimmed.frameLength = AVAudioFrameCount(remaining)
            memcpy(
                trimmed.floatChannelData![0], mono.floatChannelData![0].advanced(by: skip),
                remaining * MemoryLayout<Float>.size)
            write(trimmed)
        } else {
            write(mono)
        }
    }

    private func updatePeak(_ buffer: AVAudioPCMBuffer) {
        let blockPeak = buffer.peak
        locked { _peak = max(blockPeak, _peak * 0.9) }
    }

    private func write(_ buffer: AVAudioPCMBuffer) {
        do {
            try file?.write(from: buffer)
            aligner.record(Int64(buffer.frameLength))
        } catch { Log.write("track \(name): cannot write: \(PhraseArgument.english(of: error))") }
    }

    private func writeSilence(_ frameCount: Int64) {
        var remaining = frameCount
        let chunk: Int64 = 48_000
        while remaining > 0 {
            let chunkFrames = AVAudioFrameCount(min(remaining, chunk))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkFrames) else { return }
            buffer.frameLength = chunkFrames
            memset(buffer.floatChannelData![0], 0, Int(chunkFrames) * MemoryLayout<Float>.size)
            write(buffer)
            remaining -= Int64(chunkFrames)
        }
    }

    func close(endTime: Double) -> Double {
        var duration = 0.0
        queue.sync {
            flushHeld()
            var closingAligner = aligner
            closingAligner.tolerance = 0
            closingAligner.fine = 0
            if case .silence(let frameCount) = closingAligner.adjustment(forBlockAt: endTime) {
                writeSilence(frameCount)
            }
            duration = aligner.seconds
            file = nil
        }
        return duration
    }
}
