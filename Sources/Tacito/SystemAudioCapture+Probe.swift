import Foundation
import TacitoCore

extension SystemAudioCapture {
    static func probePermission() async -> Phrase? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(
            "tacito-probe-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            let track = try WAVTrack(url: file, name: "probe", origin: Clock.now)
            let capture = SystemAudioCapture(track: track, mode: .global)
            try await capture.start()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            await capture.stop()
            _ = track.close(endTime: Clock.now)
            return nil
        } catch {
            return PhraseArgument(error).phrase
        }
    }
}
