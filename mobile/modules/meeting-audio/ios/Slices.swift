import AVFoundation

private let windowsPerSecond = 5
private let searchedShare = 3

struct Decoded {
  let samples: [Int16]
  let rate: Int
  let last: Bool
}

func decode(_ source: URL, from start: Double, longest: Double) throws -> Decoded {
  let file = try AVAudioFile(forReading: source)
  let format = file.processingFormat
  let first = min(AVAudioFramePosition(start * format.sampleRate), file.length)
  let wanted = min(AVAudioFramePosition(longest * format.sampleRate), file.length - first)
  let last = first + wanted >= file.length
  guard wanted > 0 else { return Decoded(samples: [], rate: Int(format.sampleRate), last: true) }
  guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(wanted)) else {
    throw MeetingAudioError.noBuffer
  }
  file.framePosition = first
  try file.read(into: buffer, frameCount: AVAudioFrameCount(wanted))
  guard let channel = buffer.floatChannelData?[0] else { throw MeetingAudioError.noBuffer }
  let samples = (0..<Int(buffer.frameLength)).map { Int16(max(-1, min(1, channel[$0])) * 32767) }
  return Decoded(samples: samples, rate: Int(format.sampleRate), last: last)
}

func quietestCut(_ samples: [Int16], rate: Int) -> Int {
  let window = rate / windowsPerSecond
  var best = samples.count
  var lowest = Int.max
  for at in stride(from: samples.count - samples.count / searchedShare, through: samples.count - window, by: window / 2) {
    let loudness = samples[at..<(at + window)].reduce(0) { $0 + abs(Int($1)) }
    if loudness <= lowest {
      lowest = loudness
      best = at + window / 2
    }
  }
  return best
}

func wav(_ samples: ArraySlice<Int16>, rate: Int) -> Data {
  let bytes = samples.count * 2
  var data = Data(capacity: 44 + bytes)
  func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
  data.append(contentsOf: Array("RIFF".utf8))
  add(UInt32(36 + bytes))
  data.append(contentsOf: Array("WAVEfmt ".utf8))
  add(UInt32(16))
  add(UInt16(1))
  add(UInt16(1))
  add(UInt32(rate))
  add(UInt32(rate * 2))
  add(UInt16(2))
  add(UInt16(16))
  data.append(contentsOf: Array("data".utf8))
  add(UInt32(bytes))
  for sample in samples { add(sample) }
  return data
}
