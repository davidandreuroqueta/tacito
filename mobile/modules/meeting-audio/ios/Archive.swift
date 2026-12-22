import AVFoundation

private let framesAtOnce: AVAudioFrameCount = 65_536
private let bitRate = 48_000
private let speechRate = 16_000.0

enum MeetingAudioError: LocalizedError {
  case noBuffer
  case noSound

  var errorDescription: String? {
    switch self {
    case .noBuffer: "could not prepare an audio buffer"
    case .noSound: "the recording is empty"
    }
  }
}

func archive(_ source: URL, to destination: URL) throws {
  let partial = destination.deletingPathExtension().appendingPathExtension("partial.m4a")
  try? FileManager.default.removeItem(at: partial)
  try encode(source, to: partial)
  try? FileManager.default.removeItem(at: destination)
  try FileManager.default.moveItem(at: partial, to: destination)
}

private func encode(_ source: URL, to partial: URL) throws {
  let input = try AVAudioFile(forReading: source)
  guard input.length > 0 else { throw MeetingAudioError.noSound }
  guard
    let speech = AVAudioFormat(standardFormatWithSampleRate: speechRate, channels: 1),
    let converter = AVAudioConverter(from: input.processingFormat, to: speech)
  else { throw MeetingAudioError.noBuffer }
  converter.downmix = true
  let output = try AVAudioFile(
    forWriting: partial,
    settings: [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: speechRate,
      AVNumberOfChannelsKey: 1,
      AVEncoderBitRateKey: bitRate,
    ],
    commonFormat: speech.commonFormat, interleaved: speech.isInterleaved)
  let reader = Reader(input)
  while let buffer = try reader.converted(by: converter, to: speech) { try output.write(from: buffer) }
}

private final class Reader {
  private let file: AVAudioFile
  private var failure: Error?

  init(_ file: AVAudioFile) { self.file = file }

  func converted(by converter: AVAudioConverter, to format: AVAudioFormat) throws -> AVAudioPCMBuffer? {
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: framesAtOnce) else {
      throw MeetingAudioError.noBuffer
    }
    var problem: NSError?
    let status = converter.convert(to: buffer, error: &problem) { _, state in
      let next = self.next()
      state.pointee = next == nil ? .endOfStream : .haveData
      return next
    }
    if let error = failure ?? problem { throw error }
    return status == .error || buffer.frameLength == 0 ? nil : buffer
  }

  private func next() -> AVAudioPCMBuffer? {
    guard failure == nil, file.framePosition < file.length,
      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: framesAtOnce)
    else { return nil }
    do {
      try file.read(into: buffer)
      return buffer.frameLength == 0 ? nil : buffer
    } catch {
      failure = error
      return nil
    }
  }
}
