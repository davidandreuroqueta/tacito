import Foundation

public struct ReadingSession: Equatable, Sendable {
    public static let jump: Double = 10
    static let endMargin: Double = 0.25

    public private(set) var duration: Double = 0
    public private(set) var playing = false
    public private(set) var started = false
    public private(set) var following = true
    public private(set) var turn: Int?
    public private(set) var focus: Int?
    public private(set) var reveals = 0
    public var speed: PlaybackSpeed

    public init(speed: PlaybackSpeed = .normal) { self.speed = speed }

    public var available: Bool { duration > 0 }
    public var offersToFollow: Bool { started && !following && turn != nil }

    public mutating func load(duration: Double) { self.duration = max(0, duration) }

    public func clamped(_ position: Double) -> Double { min(max(0, position), duration) }

    public func startingPoint(_ position: Double) -> Double {
        position >= duration - Self.endMargin ? 0 : max(0, position)
    }

    public mutating func play() {
        playing = true
        started = true
    }

    public mutating func pause() { playing = false }

    public mutating func advance(to position: Double, in turns: [Turn]) {
        guard started else { return }
        turn = MeetingTranscript.turn(at: position + MeetingTranscript.lead, in: turns)
        let returnsToAnInterruptedTurn = turn.flatMap { current in focus.map { current == $0 - 1 } } ?? false
        guard turn != focus, !returnsToAnInterruptedTurn else { return }
        focus = turn
        if following { reveals += 1 }
    }

    public mutating func jump(to position: Double, in turns: [Turn], reveal: Bool = true) {
        started = true
        turn = MeetingTranscript.turn(at: position + MeetingTranscript.lead, in: turns)
        following = true
        focus = turn
        if reveal { reveals += 1 }
    }

    public mutating func scrolled(turnVisible: Bool) { if started { following = turnVisible } }

    public mutating func follow() {
        following = true
        focus = turn
        reveals += 1
    }
}
