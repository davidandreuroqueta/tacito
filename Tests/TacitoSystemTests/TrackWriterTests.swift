import AVFoundation
import TacitoSystem
import XCTest

private final class DiskThatFills: TrackFile {
    struct Full: Error {}
    var isFull = false
    var attempts = 0
    var lostWhenFull: Int64 = 0
    private(set) var samples: [Float] = []

    var length: AVAudioFramePosition { Int64(samples.count) }

    func write(from buffer: AVAudioPCMBuffer) throws {
        attempts += 1
        guard !isFull else {
            samples.removeLast(Int(lostWhenFull))
            lostWhenFull = 0
            throw Full()
        }
        samples += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
    }
}

final class TrackWriterTests: XCTestCase {
    private let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 1_000, channels: 1, interleaved: false)!
    private let disk = DiskThatFills()
    private lazy var writer: TrackWriter = {
        let writer = TrackWriter(origin: 100, format: format, file: disk)
        writer.onDiskChange = { [weak self] change in
            switch change {
            case .failed: self?.changes.append("failed")
            case .recovered(let lost): self?.changes.append("recovered \(Int(lost.rounded()))")
            }
        }
        return writer
    }()
    private var changes: [String] = []

    private func block(seconds: Double, level: Float = 1) -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(seconds * format.sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for index in 0..<Int(frames) { buffer.floatChannelData![0][index] = level }
        return buffer
    }

    func testAGapIsFilledWithSilenceSoTheAudioStaysInItsPlace() {
        XCTAssertEqual(writer.add(block(seconds: 1), at: 100), 0)
        XCTAssertEqual(writer.add(block(seconds: 1), at: 103.5), 2.5)
        XCTAssertEqual(disk.samples.count, 4_500)
        XCTAssertEqual(disk.samples[999], 1)
        XCTAssertEqual(disk.samples[1_000..<3_500].max(), 0)
        XCTAssertEqual(disk.samples[3_500], 1)
        XCTAssertEqual(writer.insertedSilence, 2.5)
    }

    func testABlockThatOverlapsLosesItsStart() {
        _ = writer.add(block(seconds: 1), at: 100)
        XCTAssertEqual(writer.add(block(seconds: 1, level: 0.5), at: 100.6), 0)
        XCTAssertEqual(disk.samples.count, 1_600)
        XCTAssertEqual(disk.samples[999], 1)
        XCTAssertEqual(disk.samples[1_000], 0.5)
        _ = writer.add(block(seconds: 0.5), at: 100.2)
        XCTAssertEqual(disk.samples.count, 1_600)
    }

    func testAFullDiskIsReportedOnceAndTriedOncePerBlock() {
        _ = writer.add(block(seconds: 1), at: 100)
        disk.isFull = true
        disk.attempts = 0
        for second in 1...60 {
            XCTAssertEqual(writer.add(block(seconds: 1), at: 100 + Double(second)), 0)
        }
        XCTAssertEqual(changes, ["failed"])
        XCTAssertEqual(disk.attempts, 60)
        XCTAssertEqual(writer.insertedSilence, 0)
    }

    func testAudioGoesBackToItsPlaceWhenThereIsSpaceAgain() {
        _ = writer.add(block(seconds: 1), at: 100)
        disk.isFull = true
        for second in 1...9 { _ = writer.add(block(seconds: 1), at: 100 + Double(second)) }
        disk.isFull = false
        XCTAssertEqual(writer.add(block(seconds: 1, level: 0.5), at: 110), 9)
        XCTAssertEqual(disk.samples.count, 11_000)
        XCTAssertEqual(disk.samples[9_999], 0)
        XCTAssertEqual(disk.samples[10_000], 0.5)
        XCTAssertEqual(changes, ["failed", "recovered 9"])
    }

    func testWhatTheFileLostWhenTheDiskFilledIsFilledToo() {
        _ = writer.add(block(seconds: 1), at: 100)
        disk.isFull = true
        disk.lostWhenFull = 200
        _ = writer.add(block(seconds: 1), at: 101)
        disk.isFull = false
        _ = writer.add(block(seconds: 1, level: 0.5), at: 102)
        XCTAssertEqual(disk.samples.count, 3_000)
        XCTAssertEqual(disk.samples[2_000], 0.5)
    }

    func testFinishingCompletesTheTrackUpToTheEnd() {
        _ = writer.add(block(seconds: 1), at: 100)
        XCTAssertEqual(writer.finish(at: 101.02), 1.02, accuracy: 0.001)
        XCTAssertEqual(disk.samples.count, 1_020)
    }

    func testFinishingWithAFullDiskEnds() {
        _ = writer.add(block(seconds: 1), at: 100)
        disk.isFull = true
        disk.attempts = 0
        XCTAssertEqual(writer.finish(at: 3_700), 1)
        XCTAssertEqual(disk.attempts, 1)
    }

    func testARealFileKeepsWhatIsWritten() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        func record() throws {
            let file = try AVAudioFile(
                forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let writer = TrackWriter(origin: 0, format: format, file: file)
            _ = writer.add(block(seconds: 1), at: 0)
            _ = writer.add(block(seconds: 1), at: 2)
            XCTAssertEqual(writer.finish(at: 4), 4)
        }
        try record()
        XCTAssertEqual(try AVAudioFile(forReading: url).length, 4_000)
    }
}
