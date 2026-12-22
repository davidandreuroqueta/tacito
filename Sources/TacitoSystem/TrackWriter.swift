import AVFoundation
import TacitoCore

public protocol TrackFile: AnyObject {
    var length: AVAudioFramePosition { get }
    func write(from buffer: AVAudioPCMBuffer) throws
}

extension AVAudioFile: TrackFile {}

public final class TrackWriter {
    public enum DiskChange {
        case failed(Error)
        case recovered(lost: Double)
    }

    public private(set) var insertedSilence: Double = 0
    public var onDiskChange: ((DiskChange) -> Void)?
    private let format: AVAudioFormat
    private let file: TrackFile
    private var aligner: TrackAligner
    private var failedAt: Double?

    public init(origin: Double, format: AVAudioFormat, file: TrackFile) {
        self.format = format
        self.file = file
        self.aligner = TrackAligner(origin: origin, sampleRate: format.sampleRate)
    }

    public func add(_ block: AVAudioPCMBuffer, at time: Double) -> Double {
        var skipped = 0
        var silence: Int64 = 0
        switch aligner.adjustment(forBlockAt: time) {
        case .none: break
        case .silence(let frames): silence = frames
        case .discard(let frames): skipped = Int(min(Int64(block.frameLength), frames))
        }
        guard writeSilence(silence, at: time) else { return 0 }
        if let rest = block.dropping(first: skipped), write(rest, at: time), let failedAt {
            self.failedAt = nil
            onDiskChange?(.recovered(lost: time - failedAt))
        }
        return Double(silence) / format.sampleRate
    }

    public func finish(at endTime: Double) -> Double {
        aligner.tolerance = 0
        aligner.fine = 0
        if case .silence(let frames) = aligner.adjustment(forBlockAt: endTime) {
            _ = writeSilence(frames, at: endTime)
        }
        return aligner.seconds
    }

    private func writeSilence(_ frames: Int64, at time: Double) -> Bool {
        var remaining = frames
        while remaining > 0 {
            let chunk = min(remaining, Int64(format.sampleRate))
            guard let silence = AVAudioPCMBuffer.silence(frames: AVAudioFrameCount(chunk), format: format),
                write(silence, at: time)
            else { return false }
            insertedSilence += Double(chunk) / format.sampleRate
            remaining -= chunk
        }
        return true
    }

    private func write(_ buffer: AVAudioPCMBuffer, at time: Double) -> Bool {
        do {
            try file.write(from: buffer)
            aligner.record(Int64(buffer.frameLength))
            return true
        } catch {
            aligner.resume(from: file.length)
            if failedAt == nil {
                failedAt = time
                onDiskChange?(.failed(error))
            }
            return false
        }
    }
}

extension AVAudioPCMBuffer {
    fileprivate static func silence(frames: AVAudioFrameCount, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        buffer.frameLength = frames
        memset(buffer.floatChannelData![0], 0, Int(frames) * MemoryLayout<Float>.size)
        return buffer
    }

    fileprivate func dropping(first skipped: Int) -> AVAudioPCMBuffer? {
        guard skipped > 0 else { return self }
        let remaining = Int(frameLength) - skipped
        guard remaining > 0,
            let rest = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(remaining))
        else { return nil }
        rest.frameLength = AVAudioFrameCount(remaining)
        memcpy(
            rest.floatChannelData![0], floatChannelData![0].advanced(by: skipped),
            remaining * MemoryLayout<Float>.size)
        return rest
    }
}
