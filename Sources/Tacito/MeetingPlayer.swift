import Foundation
import TacitoCore

@MainActor
final class PlaybackClock: ObservableObject {
    @Published var position = 0.0
}

@MainActor
final class MeetingPlayer: ObservableObject {
    @Published private(set) var session = ReadingSession(speed: Preferences.playbackSpeed)
    let clock = PlaybackClock()
    var onError: (String?) -> Void = { _ in }
    private let player = AudioClipPlayer()
    private var folder: URL?
    private var files: [URL] = []
    private var turns: [Turn] = []
    private var ticker: Timer?
    private static let tick = 0.1

    init() { player.onStop = { [weak self] in self?.stopped() } }

    func load(_ meetingFolder: URL, turns: [Turn]) {
        if folder != meetingFolder {
            pause()
            folder = meetingFolder
            files = []
            clock.position = 0
            session = ReadingSession(speed: session.speed)
        }
        self.turns = turns
        update { $0.advance(to: clock.position, in: turns) }
        let found = audioFiles()
        guard found != files else { return }
        files = found
        update { $0.load(duration: found.isEmpty ? 0 : max($0.duration, turns.map(\.end).max() ?? 0)) }
        Task { [weak self] in
            let measured = await Task.detached(priority: .userInitiated) { AudioClipPlayer.duration(found) }.value
            guard let self, self.files == found, measured > 0 else { return }
            self.update { $0.load(duration: measured) }
        }
    }

    func show(_ session: ReadingSession, at position: Double) {
        self.session = session
        clock.position = position
    }

    func toggle() {
        guard !session.playing else { return pause() }
        let start = session.startingPoint(clock.position)
        start == clock.position ? resume() : jump(to: start)
    }

    func play(_ turn: Turn) {
        guard session.available else { return }
        jump(to: MeetingTranscript.start(of: turn), reveal: false)
    }

    func seek(to position: Double) {
        let target = session.clamped(position)
        if session.playing {
            jump(to: target)
        } else {
            clock.position = target
            update { $0.jump(to: target, in: turns) }
        }
    }

    func jump(by seconds: Double) { seek(to: clock.position + seconds) }

    func change(speed: PlaybackSpeed) {
        Preferences.playbackSpeed = speed
        update { $0.speed = speed }
        if session.playing { resume() }
    }

    func pause() { player.stop() }

    func follow() { update { $0.follow() } }

    func scrolled(turnVisible: Bool) { update { $0.scrolled(turnVisible: turnVisible) } }

    private func resume() {
        let position = clock.position
        play(from: position) { [turns] in $0.advance(to: position, in: turns) }
    }

    private func jump(to position: Double, reveal: Bool = true) {
        play(from: position) { [turns] in $0.jump(to: position, in: turns, reveal: reveal) }
    }

    private func play(from position: Double, arrive: (inout ReadingSession) -> Void) {
        files = audioFiles()
        do {
            try player.play(files, from: position, speed: session.speed)
        } catch {
            onError(L10n.text("I cannot play the audio of this meeting: %@", error.localizedDescription))
            return
        }
        guard player.position != nil else {
            onError(L10n.text("I cannot find the audio of this meeting in its folder."))
            return
        }
        onError(nil)
        clock.position = position
        update {
            $0.play()
            arrive(&$0)
        }
        ticker?.invalidate()
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func advance() {
        guard session.playing, let position = player.position else { return }
        clock.position = position
        update { $0.advance(to: position, in: turns) }
    }

    private func stopped() {
        ticker?.invalidate()
        ticker = nil
        update { $0.pause() }
        if session.duration - clock.position < 4 * Self.tick * session.speed.rawValue {
            clock.position = session.duration
        }
    }

    private func audioFiles() -> [URL] {
        guard let folder else { return [] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return MeetingTranscript.audioFiles(names).map(folder.appendingPathComponent)
    }

    private func update(_ change: (inout ReadingSession) -> Void) {
        var changed = session
        change(&changed)
        if changed != session { session = changed }
    }
}
