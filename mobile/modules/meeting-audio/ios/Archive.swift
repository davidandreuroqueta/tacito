import AVFoundation

private let framesAtOnce: AVAudioFrameCount = 65_536
private let bitRate = 48_000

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
  let format = input.processingFormat
  let output = try AVAudioFile(
    forWriting: partial,
    settings: [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: format.sampleRate,
      AVNumberOfChannelsKey: format.channelCount,
      AVEncoderBitRateKey: bitRate,
    ],
    commonFormat: format.commonFormat, interleaved: format.isInterleaved)
  guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: framesAtOnce) else {
    throw MeetingAudioError.noBuffer
  }
  while input.framePosition < input.length {
    try input.read(into: buffer)
    if buffer.frameLength == 0 { break }
    try output.write(from: buffer)
  }
}
