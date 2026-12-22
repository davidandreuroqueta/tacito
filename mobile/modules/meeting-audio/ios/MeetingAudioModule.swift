import AVFoundation
import ExpoModulesCore

public final class MeetingAudioModule: Module {
  public func definition() -> ModuleDefinition {
    Name("MeetingAudio")

    AsyncFunction("seconds") { (source: URL) -> Double in
      let file = try AVAudioFile(forReading: source)
      return Double(file.length) / file.processingFormat.sampleRate
    }

    AsyncFunction("archive") { (source: URL, destination: URL) in
      try archive(source, to: destination)
    }

    AsyncFunction("slice") { (source: URL, destination: URL, start: Double, longest: Double) -> [String: Any] in
      let part = try decode(source, from: start, longest: longest)
      let length = part.last ? part.samples.count : quietestCut(part.samples, rate: part.rate)
      let kept = part.samples.prefix(length)
      try wav(kept, rate: part.rate).write(to: destination, options: .atomic)
      return [
        "end": start + Double(length) / Double(part.rate),
        "last": part.last,
        "peak": Double(kept.reduce(0) { max($0, abs(Int($1))) }) / 32768,
      ]
    }

    AsyncFunction("allowHaptics") {
      try AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(true)
    }

    AsyncFunction("setInBackup") { (path: URL, included: Bool) in
      var values = URLResourceValues()
      values.isExcludedFromBackup = !included
      var url = path
      try url.setResourceValues(values)
    }
  }
}
