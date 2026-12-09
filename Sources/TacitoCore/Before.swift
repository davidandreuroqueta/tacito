import Foundation

public struct Goal: Codable, Equatable, Hashable, Sendable {
    public var text: String
    public var covered: Bool

    public init(text: String, covered: Bool = false) {
        self.text = text
        self.covered = covered
    }

    public init(from decoder: Decoder) throws {
        if let plainText = try? decoder.singleValueContainer().decode(String.self) {
            text = plainText
            covered = false
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = try container.decode(String.self, forKey: .text)
        covered = try container.decodeIfPresent(Bool.self, forKey: .covered) ?? false
    }
}

public struct PreviousMeeting: Codable, Equatable, Hashable, Sendable {
    public var folder: String
    public var date: String
    public var title: String
}

public struct OpenTask: Codable, Equatable, Hashable, Sendable {
    public var text: String
    public var owner: String?
    public var date: String?
    public var title: String?
    public var folder: String?

    public init(text: String, owner: String? = nil, date: String? = nil, title: String? = nil, folder: String? = nil) {
        self.text = text
        self.owner = owner
        self.date = date
        self.title = title
        self.folder = folder
    }
}

public struct Brief: Codable, Equatable, Sendable {
    public var briefMd: String
    public var goals: [Goal]
    public var ai: Bool
    public var previous: [PreviousMeeting]
    public var openTasks: [OpenTask]
    public var warning: String?

    enum CodingKeys: String, CodingKey {
        case briefMd = "brief_md"
        case goals, ai, previous, warning
        case openTasks = "open_tasks"
    }

    public init(
        briefMd: String, goals: [Goal], ai: Bool = false, previous: [PreviousMeeting] = [],
        openTasks: [OpenTask] = [], warning: String? = nil
    ) {
        self.briefMd = briefMd
        self.goals = goals
        self.ai = ai
        self.previous = previous
        self.openTasks = openTasks
        self.warning = warning
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        briefMd = try container.decodeIfPresent(String.self, forKey: .briefMd) ?? ""
        goals = try container.decodeIfPresent([Goal].self, forKey: .goals) ?? []
        ai = try container.decodeIfPresent(Bool.self, forKey: .ai) ?? false
        previous = try container.decodeIfPresent([PreviousMeeting].self, forKey: .previous) ?? []
        openTasks = try container.decodeIfPresent([OpenTask].self, forKey: .openTasks) ?? []
        warning = try container.decodeIfPresent(String.self, forKey: .warning)
    }
}

public struct BriefEvent: Equatable, Sendable {
    public var title: String
    public var start: Date
    public var end: Date?
    public var participants: [String]

    public init(title: String, start: Date, end: Date?, participants: [String]) {
        self.title = title
        self.start = start
        self.end = end
        self.participants = participants
    }
}

public enum Before {
    public static let fileName = "brief.json"
    public static let budget: Double = 150
    static let maxTitle = 300
    static let maxParticipants = 100

    public static func iso(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    public static func arguments(_ event: BriefEvent, folder: String?, timeZone: TimeZone) -> [String] {
        let participants = event.participants
            .map { $0.replacingOccurrences(of: ",", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .prefix(maxParticipants)
        var arguments = [
            "brief", "event", "--title", String(event.title.prefix(maxTitle)), "--start",
            iso(event.start, timeZone: timeZone),
        ]
        if let end = event.end { arguments += ["--end", iso(end, timeZone: timeZone)] }
        if !participants.isEmpty { arguments += ["--participants", participants.joined(separator: ",")] }
        if let folder { arguments += ["--folder", folder] }
        return arguments
    }

    public static func parse(output: String, code: Int32) -> Result<Brief, CommandFailure> {
        PipelineCommand.parse(Brief.self, output: output, code: code)
    }

    public static func read(_ data: Data) -> Brief? {
        guard data.count <= 1_000_000 else { return nil }
        return PipelineCommand.read(Brief.self, LegacyKeys.upgrade(.brief, data))
    }

    public static func withGoals(_ data: Data?, goals: [Goal]) -> Data? {
        var brief =
            data.flatMap { (try? JSONSerialization.jsonObject(with: LegacyKeys.upgrade(.brief, $0))) as? [String: Any] }
            ?? ["ok": true]
        brief["goals"] =
            goals
            .map { Goal(text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), covered: $0.covered) }
            .filter { !$0.text.isEmpty }
            .map { ["text": $0.text, "covered": $0.covered] as [String: Any] }
        return try? JSONSerialization.data(withJSONObject: brief, options: [.sortedKeys])
    }
}

public struct EventTiming: Equatable, Sendable {
    public let start: Date
    public let end: Date

    public init?(start: Date, end: Date) {
        guard end > start else { return nil }
        self.start = start
        self.end = end
    }

    public var duration: Double { end.timeIntervalSince(start) }
    public var noticeMoment: Date { start.addingTimeInterval(duration * 2 / 3) }

    public func remaining(_ now: Date) -> Double { max(0, end.timeIntervalSince(now)) }

    public func minutesRemaining(_ now: Date) -> Int { Int((remaining(now) / 60).rounded(.up)) }

    public func progress(_ now: Date) -> Double { min(1, max(0, now.timeIntervalSince(start) / duration)) }

    public func remainingText(_ now: Date) -> String {
        let secondsLeft = remaining(now)
        if secondsLeft <= 0 { return L10n.text("Time is up") }
        if secondsLeft < 60 { return L10n.text("Less than 1 min left") }
        return L10n.text("%lld min left", minutesRemaining(now))
    }
}

public struct TwoThirdsNotice: Equatable, Sendable {
    public private(set) var visible = false
    public private(set) var used = false

    public init() {}

    public mutating func review(now: Date, timing: EventTiming?, pending: Int) {
        if visible && pending == 0 { visible = false }
        guard !used, let timing, pending > 0, now >= timing.noticeMoment, now < timing.end else { return }
        visible = true
        used = true
    }

    public mutating func close() {
        visible = false
        used = true
    }
}
