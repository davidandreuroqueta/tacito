import AVFoundation
import Foundation
import TacitoCore

@MainActor
final class AudioClipPlayer: NSObject, AVAudioPlayerDelegate {
    private static let everyone = NSHashTable<AudioClipPlayer>.weakObjects()
    private static let syncedStart = 0.05
    private var players: [AVAudioPlayer] = []
    private var stopTimer: DispatchWorkItem?
    var onStop: () -> Void = {}

    override init() {
        super.init()
        Self.everyone.add(self)
    }

    static func stopAll(except playing: AudioClipPlayer? = nil) {
        for player in everyone.allObjects where player !== playing { player.stop() }
    }

    var position: Double? { players.first?.currentTime }

    nonisolated static func duration(_ files: [URL]) -> Double {
        files.compactMap { try? AVAudioPlayer(contentsOf: $0).duration }.max() ?? 0
    }

    func play(_ file: URL, from start: Double, seconds: Double? = nil) throws {
        try play([file], from: start)
        guard let seconds else { return }
        let timer = DispatchWorkItem { [weak self] in self?.stop() }
        stopTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: timer)
    }

    func play(_ tracks: [URL], from start: Double, speed: PlaybackSpeed = .normal) throws {
        stop()
        Self.stopAll(except: self)
        let opened = try open(tracks)
        let begin = min(start, max(0, (opened.map(\.duration).max() ?? 0) - 0.5))
        players = opened.filter { $0.duration > begin }
        for player in players {
            player.delegate = self
            player.enableRate = true
            player.rate = Float(speed.rawValue)
            player.prepareToPlay()
            player.currentTime = begin
        }
        let together = (players.first?.deviceCurrentTime ?? 0) + Self.syncedStart
        for player in players { player.play(atTime: together) }
    }

    private func open(_ tracks: [URL]) throws -> [AVAudioPlayer] {
        var failure: Error?
        let opened = tracks.compactMap { track in
            do { return try AVAudioPlayer(contentsOf: track) } catch {
                failure = error
                return nil
            }
        }
        if opened.isEmpty, let failure { throw failure }
        return opened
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
        guard !players.isEmpty else { return }
        for player in players { player.stop() }
        players = []
        onStop()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, self.players.contains(where: { ObjectIdentifier($0) == finished }) else { return }
            if self.players.count == 1 {
                self.stop()
            } else {
                self.players.removeAll { ObjectIdentifier($0) == finished }
            }
        }
    }
}
