import Foundation

public struct DetectionMachine: Sendable {
    public enum Phase: Equatable, Sendable { case free, candidate, asking, ignored, recording }

    public private(set) var phase: Phase = .free
    public private(set) var app: String?
    public private(set) var recordingStart: Date?
    public private(set) var recordingEvent: CalendarEventRef?
    public private(set) var lastChange: String?
    public private(set) var dismissedEvents: Set<String> = []
    private var micSince: Date?
    private var noMicSince: Date?
    private var endWait: Double = 0

    public func secondsUntilStop(now: Date) -> Double? {
        guard phase == .recording, app != nil, let releasedAt = noMicSince else { return nil }
        return max(0, endWait - now.timeIntervalSince(releasedAt))
    }

    public var detectAfterSeconds: Double
    public var endAfterSeconds: Double
    public var maxHours: Double

    public init(detectAfterSeconds: Double = 5, endAfterSeconds: Double = 20, maxHours: Double = 4) {
        self.detectAfterSeconds = detectAfterSeconds
        self.endAfterSeconds = endAfterSeconds
        self.maxHours = maxHours
    }

    public mutating func tick(_ observation: Observation) -> [DetectionAction] {
        switch phase {
        case .free:
            if let meetingApp = observation.appInMeeting {
                phase = .candidate
                app = meetingApp
                micSince = observation.now
            }
            return []

        case .candidate:
            return tickCandidate(observation)

        case .asking:
            if continues(observation) { return [] }
            reset()
            return [.withdrawPrompt]

        case .ignored:
            if !continues(observation) { reset() }
            return []

        case .recording:
            return tickRecording(observation)
        }
    }

    private mutating func tickCandidate(_ observation: Observation) -> [DetectionAction] {
        guard let meetingApp = observation.appInMeeting else {
            reset()
            return []
        }
        app = meetingApp
        if observation.now.timeIntervalSince(micSince ?? observation.now) >= detectAfterSeconds {
            phase = .asking
            noMicSince = nil
            return [.ask(app: meetingApp)]
        }
        return []
    }

    private mutating func tickRecording(_ observation: Observation) -> [DetectionAction] {
        if let start = recordingStart, observation.now.timeIntervalSince(start) >= maxHours * 3600 {
            reset()
            return [.stop(reason: .maxDuration)]
        }
        guard let recordedApp = app else { return [] }
        let releasedAt = noMicSince
        if continues(observation) {
            if let releasedAt, noMicSince == nil, let start = recordingStart,
                let change = MeetingChange.detect(
                    recorded: recordingEvent,
                    now: observation.event.flatMap { dismissedEvents.contains($0.id) ? nil : $0 },
                    recordingStart: start)
            {
                let releasedSeconds = Int(observation.now.timeIntervalSince(releasedAt).rounded())
                reset()
                lastChange = "\(recordedApp) released the mic \(releasedSeconds) s and \(change)"
                phase = .asking
                app = recordedApp
                return [.stop(reason: .meetingChanged), .ask(app: recordedApp)]
            }
            return []
        }
        reset()
        return [.stop(reason: .meetingEnded)]
    }

    private mutating func continues(_ observation: Observation) -> Bool {
        guard let meetingApp = app else { return true }
        if observation.withMic.contains(meetingApp) {
            noMicSince = nil
            return true
        }
        if noMicSince == nil { noMicSince = observation.now }
        let wait = observation.running.contains(meetingApp) ? endAfterSeconds : min(5, endAfterSeconds)
        endWait = wait
        return observation.now.timeIntervalSince(noMicSince!) < wait
    }

    private mutating func reset() {
        phase = .free
        app = nil
        micSince = nil
        noMicSince = nil
        recordingStart = nil
        recordingEvent = nil
        dismissedEvents = []
    }

    public var eventsToSkip: Set<String> { dismissedEvents.union(recordingEvent.map { [$0.id] } ?? []) }

    public mutating func startRecording(
        now: Date, app newApp: String? = nil, event: CalendarEventRef? = nil, dismissed: Set<String> = []
    ) {
        if let newApp { app = newApp }
        phase = .recording
        recordingStart = now
        noMicSince = nil
        micSince = nil
        recordingEvent = event
        dismissedEvents = dismissed.subtracting(event.map { [$0.id] } ?? [])
    }

    public mutating func changeRecordingEvent(_ event: CalendarEventRef?) {
        guard phase == .recording else { return }
        if let previous = recordingEvent { dismissedEvents.insert(previous.id) }
        if let event { dismissedEvents.remove(event.id) }
        recordingEvent = event
    }

    public mutating func ignore() {
        guard phase == .asking || phase == .candidate else { return }
        phase = .ignored
        noMicSince = nil
    }

    public mutating func stopManually(meetingContinues: Bool) {
        let previousApp = app
        reset()
        if meetingContinues, let previousApp {
            phase = .ignored
            app = previousApp
        }
    }
}
