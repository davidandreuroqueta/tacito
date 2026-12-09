import AVFoundation
import Foundation
import TacitoCore

@MainActor
final class AudioClipPlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var stopTimer: DispatchWorkItem?
    var onStop: () -> Void = {}

    func play(_ file: URL, from start: Double, seconds: Double? = nil) throws {
        stop()
        let audio = try AVAudioPlayer(contentsOf: file)
        audio.delegate = self
        audio.currentTime = min(start, max(0, audio.duration - 0.5))
        audio.play()
        player = audio
        guard let seconds else { return }
        let timer = DispatchWorkItem { [weak self] in self?.stop() }
        stopTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: timer)
    }

    func play(_ voice: Voice, in folder: URL) -> String? {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        guard let name = Voices.audio(track: voice.track, files: files) else {
            stop()
            return L10n.text("I cannot find the audio of the “%@” track.", voice.track)
        }
        let segment = Voices.segment(voice)
        do {
            try play(folder.appendingPathComponent(name), from: segment.start, seconds: segment.end - segment.start)
            return nil
        } catch {
            return L10n.text("I cannot play %@: %@", name, error.localizedDescription)
        }
    }

    func stop() {
        stopTimer?.cancel()
        stopTimer = nil
        let wasPlaying = player != nil
        player?.stop()
        player = nil
        if wasPlaying { onStop() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == finished else { return }
            self.stop()
        }
    }
}
