import EventKit
import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class MeetingCalendar {
    struct Event {
        let title: String
        let start: Date
        let end: Date
        let participants: [String]
        let organizer: String?
        let calendar: String
        let url: String?
        let id: String
        var attendees: [Attendee] = []

        var reference: CalendarEventRef { CalendarEventRef(id: id, title: title, start: start, end: end) }

        var json: [String: Any] {
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = .current
            return MeetingMeta.event(
                id: id, title: title, start: formatter.string(from: start), end: formatter.string(from: end),
                participants: participants, calendar: calendar, organizer: organizer, url: url,
                attendees: attendees)
        }
    }

    private let store = EKEventStore()
    private var cache: (when: Date, events: [EKEvent])?
    static let videoPatterns = [
        "teams.microsoft.com", "teams.live.com", "meet.google.com", "zoom.us/", "webex.com",
        "slack.com/huddle", "whereby.com", "facetime.apple.com",
    ]

    var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestPermission() {
        guard !allowed else { return }
        store.requestFullAccessToEvents { granted, failure in
            Log.write("calendar: \(granted ? "allowed" : "NOT allowed") \(failure.map { "\($0)" } ?? "")")
        }
    }

    private func events(near now: Date, margin: TimeInterval) -> [EKEvent] {
        guard allowed else { return [] }
        if let cache, now.timeIntervalSince(cache.when) < 60 { return cache.events }
        let predicate = store.predicateForEvents(
            withStart: now.addingTimeInterval(-6 * 3600),
            end: now.addingTimeInterval(margin + 3600), calendars: nil)
        let found = store.events(matching: predicate).filter { !$0.isAllDay && $0.status != .canceled }
        cache = (now, found)
        return found
    }

    private func videoLink(_ event: EKEvent) -> String? {
        let text = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }.joined(separator: " ")
        guard let expression = try? NSRegularExpression(pattern: "https?://[^\\s<>\"')]+") else { return nil }
        let nsText = text as NSString
        for match in expression.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            let link = nsText.substring(with: match.range)
            if MeetingCalendar.videoPatterns.contains(where: { link.lowercased().contains($0) }) { return link }
        }
        return nil
    }

    private func isIgnoredOrTooLong(_ event: EKEvent, ignored: [String]) -> Bool {
        let calendarTitle = (event.calendar?.title ?? "").lowercased()
        if ignored.contains(where: { calendarTitle.contains($0.lowercased()) }) { return true }
        return event.endDate.timeIntervalSince(event.startDate) > 6 * 3600
    }

    private func makeEvent(_ event: EKEvent, participants: [String], attendees: [Attendee] = []) -> Event {
        Event(
            title: event.title ?? L10n.text("Meeting"), start: event.startDate, end: event.endDate,
            participants: participants, organizer: event.organizer?.name, calendar: event.calendar?.title ?? "",
            url: videoLink(event),
            id: event.calendarItemExternalIdentifier ?? event.eventIdentifier ?? UUID().uuidString,
            attendees: attendees)
    }

    func currentEvent(now: Date = Date(), marginMinutes: Double, ignored: [String], app: String? = nil) -> Event? {
        candidates(now: now, marginMinutes: marginMinutes, ignored: ignored, app: app).first
    }

    func candidates(
        now: Date = Date(), since: Date? = nil, marginMinutes: Double, ignored: [String], app: String? = nil
    ) -> [Event] {
        let margin = marginMinutes * 60
        let from = since ?? now
        let found = events(near: now, margin: margin).filter { event in
            if isIgnoredOrTooLong(event, ignored: ignored) { return false }
            return event.startDate.addingTimeInterval(-margin) <= now
                && from <= event.endDate.addingTimeInterval(margin / 2)
        }
        func score(_ event: EKEvent) -> Double {
            var points = -abs(event.startDate.timeIntervalSince(from)) / 60
            if let link = videoLink(event) {
                points += 100
                if let app, link.lowercased().contains(app.lowercased()) { points += 50 }
            }
            if event.startDate <= from && from <= event.endDate { points += 30 }
            return points
        }
        let ranked = found.map { (event: $0, score: score($0)) }.sorted { left, right in
            if left.score != right.score { return left.score > right.score }
            if left.event.startDate != right.event.startDate { return left.event.startDate < right.event.startDate }
            return (left.event.eventIdentifier ?? "") < (right.event.eventIdentifier ?? "")
        }
        return ranked.map(\.event).map { event in
            let attendees = event.attendees ?? []
            let participants = attendees.compactMap { participant -> String? in
                if let name = participant.name, !name.isEmpty { return name }
                let address = participant.url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
                return address.isEmpty ? nil : address
            }
            return makeEvent(
                event, participants: participants,
                attendees: attendees.compactMap { Attendee.from(name: $0.name, url: $0.url.absoluteString) })
        }
    }

    func dayEvents(_ now: Date = Date(), ignored: [String]) -> [DayEvent] {
        guard allowed else { return [] }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .filter { event in
                let calendarTitle = (event.calendar?.title ?? "").lowercased()
                return !event.isAllDay && event.status != .canceled
                    && !ignored.contains { calendarTitle.contains($0.lowercased()) }
            }
            .map { event in
                DayEvent(
                    title: event.title ?? L10n.text("Meeting"), start: event.startDate, end: event.endDate,
                    participants: (event.attendees ?? [])
                        .compactMap { Attendee.from(name: $0.name, url: $0.url.absoluteString) }
                        .flatMap { attendee in
                            attendee.email.map { $0 == attendee.name ? [$0] : [attendee.name, $0] } ?? [attendee.name]
                        })
            }
    }

    var eventStore: EKEventStore { store }

    func newEvent(
        now: Date = Date(), marginMinutes: Double, ignored: [String], excluded: Set<String>,
        after recordingStart: Date
    ) -> Event? {
        let margin = marginMinutes * 60
        let candidates = events(near: now, margin: margin).filter { event in
            if isIgnoredOrTooLong(event, ignored: ignored) { return false }
            if event.attendees?.first(where: { $0.isCurrentUser })?.participantStatus == .declined { return false }
            let id = event.calendarItemExternalIdentifier ?? event.eventIdentifier
            if let id, excluded.contains(id) { return false }
            return videoLink(event) != nil && event.startDate > recordingStart
                && event.startDate.addingTimeInterval(-margin) <= now && now <= event.endDate
        }
        guard
            let closest = candidates.min(by: {
                abs($0.startDate.timeIntervalSince(now)) < abs($1.startDate.timeIntervalSince(now))
            })
        else { return nil }
        return makeEvent(closest, participants: [])
    }

    func hasVideoMeeting(now: Date = Date(), marginMinutes: Double, ignored: [String]) -> Bool {
        guard let event = currentEvent(now: now, marginMinutes: marginMinutes, ignored: ignored) else { return false }
        return event.url != nil
    }
}
