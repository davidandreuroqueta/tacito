import AVFoundation
import Foundation

extension AVAudioPCMBuffer {
    static func copy(of list: UnsafePointer<AudioBufferList>, index: Int, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sources = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard sources.count > 0 else { return nil }
        let source = sources[min(index, sources.count - 1)]
        let bytesPerFrame = Int(format.streamDescription.pointee.mBytesPerFrame)
        guard bytesPerFrame > 0, let data = source.mData else { return nil }
        let frames = AVAudioFrameCount(Int(source.mDataByteSize) / bytesPerFrame)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        buffer.frameLength = frames
        let destinations = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        guard let destination = destinations[0].mData else { return nil }
        memcpy(destination, data, min(Int(source.mDataByteSize), Int(destinations[0].mDataByteSize)))
        return buffer
    }

    func relabeled(sampleRate: Double) -> AVAudioPCMBuffer? {
        var streamDescription = format.streamDescription.pointee
        streamDescription.mSampleRate = sampleRate
        guard
            let relabeledFormat = AVAudioFormat(
                streamDescription: &streamDescription, channelLayout: format.channelLayout),
            let copy = AVAudioPCMBuffer(pcmFormat: relabeledFormat, frameCapacity: frameLength)
        else { return nil }
        copy.frameLength = frameLength
        let sources = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audioBufferList))
        let destinations = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for index in 0..<min(sources.count, destinations.count) {
            guard let source = sources[index].mData, let destination = destinations[index].mData else { continue }
            memcpy(destination, source, min(Int(sources[index].mDataByteSize), Int(destinations[index].mDataByteSize)))
        }
        return copy
    }

    var peak: Float {
        let samples = floatChannelData![0]
        var peak: Float = 0
        for index in 0..<Int(frameLength) { peak = max(peak, abs(samples[index])) }
        return peak
    }
}
