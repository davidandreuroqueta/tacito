import AVFoundation
import CoreMedia
import XCTest

@testable import TacitoSystem

final class SampleBufferPCMTests: XCTestCase {
    private func sampleBuffer(channels: UInt32, frames: Int, value: Float) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4 * channels, mFramesPerPacket: 1, mBytesPerFrame: 4 * channels,
            mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
        var description: CMAudioFormatDescription?
        XCTAssertEqual(
            CMAudioFormatDescriptionCreate(
                allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
                extensions: nil, formatDescriptionOut: &description), noErr)
        let samples = [Float](repeating: value, count: frames * Int(channels))
        let length = samples.count * MemoryLayout<Float>.size
        var block: CMBlockBuffer?
        XCTAssertEqual(
            CMBlockBufferCreateWithMemoryBlock(
                allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil, customBlockSource: nil,
                offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block),
            noErr)
        _ = samples.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(
                with: raw.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: length)
        }
        var buffer: CMSampleBuffer?
        XCTAssertEqual(
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil, dataBuffer: block!, formatDescription: description!, sampleCount: frames,
                presentationTimeStamp: CMTime(value: 0, timescale: 48_000), packetDescriptions: nil,
                sampleBufferOut: &buffer), noErr)
        return try XCTUnwrap(buffer)
    }

    func testConvertsAMonoMicrophoneBlock() throws {
        let pcm = try XCTUnwrap(SampleBufferPCM.buffer(from: try sampleBuffer(channels: 1, frames: 480, value: 0.25)))
        XCTAssertEqual(pcm.frameLength, 480)
        XCTAssertEqual(pcm.format.channelCount, 1)
        XCTAssertEqual(pcm.floatChannelData?[0][479], 0.25)
    }

    func testSkipsAFormatAVAudioFormatCannotRepresentInsteadOfCrashing() throws {
        XCTAssertNil(SampleBufferPCM.buffer(from: try sampleBuffer(channels: 3, frames: 480, value: 0.25)))
    }
}
