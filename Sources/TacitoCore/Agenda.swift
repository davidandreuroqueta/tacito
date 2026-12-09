import Foundation

public struct Attendee: Equatable, Hashable, Sendable {
    public var name: String
    public var email: String?

    public init(name: String, email: String?) {
        self.name = name
        self.email = email
    }

    public static func email(fromURL url: String) -> String? {
        guard url.lowercased().hasPrefix("mailto:") else { return nil }
        let rest = String(url.dropFirst("mailto:".count))
        let withoutQuery = rest.split(separator: "?", maxSplits: 1).first.map(String.init) ?? ""
        let address = (withoutQuery.removingPercentEncoding ?? withoutQuery).trimmingCharacters(in: .whitespaces)
        return Mailto.isValid(address) ? address : nil
    }

    public static func from(name: String?, url: String) -> Attendee? {
        let email = email(fromURL: url)
        let trimmedName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let visible = trimmedName.isEmpty ? email : trimmedName else { return nil }
        return Attendee(name: visible, email: email)
    }
}

public struct AgendaEvent: Codable, Equatable, Sendable {
    public var title: String
    public var start: String
    public var end: String
    public var participants: [String]

}

public struct TodayAgenda: Codable, Equatable, Sendable {
    public var date: String
    public var generatedAt: String
    public var events: [AgendaEvent]

    enum CodingKeys: String, CodingKey {
        case date
        case generatedAt = "generated_at"
        case events
    }
}

public struct DayEvent: Equatable, Sendable {
    public var title: String
    public var start: Date
    public var end: Date
    public var participants: [String]

    public init(title: String, start: Date, end: Date, participants: [String]) {
        self.title = title
        self.start = start
        self.end = end
        self.participants = participants
    }
}

public enum Agenda {
    public static var path: String { ConfigFiles.path("today-agenda.json") }
    public static let maxEvents = 50
    public static let maxBytes = 1_000_000

    public static func day(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    public static func build(_ events: [DayEvent], now: Date, timeZone: TimeZone) -> TodayAgenda {
        let today = day(now, timeZone: timeZone)
        let eventsOfDay =
            events
            .filter { $0.end > $0.start && day($0.start, timeZone: timeZone) == today }
            .sorted { $0.start < $1.start }
            .prefix(maxEvents)
            .map { event in
                AgendaEvent(
                    title: String(event.title.prefix(300)), start: Before.iso(event.start, timeZone: timeZone),
                    end: Before.iso(event.end, timeZone: timeZone), participants: Array(event.participants.prefix(100)))
            }
        return TodayAgenda(date: today, generatedAt: Before.iso(now, timeZone: timeZone), events: Array(eventsOfDay))
    }

    public static func data(_ agenda: TodayAgenda) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(agenda), data.count <= maxBytes else { return nil }
        return data
    }

    public static func isDue(lastDay: String?, now: Date, timeZone: TimeZone) -> Bool {
        lastDay != day(now, timeZone: timeZone)
    }
}
