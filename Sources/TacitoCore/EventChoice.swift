import Foundation

public enum EventChoice: Equatable, Sendable {
    case event(CalendarEventRef)
    case noEvent

    public var reference: CalendarEventRef? {
        if case .event(let reference) = self { return reference }
        return nil
    }

    public static func distinct<Item>(_ items: [Item], id: (Item) -> String) -> [Item] {
        var seen: Set<String> = []
        return items.filter { seen.insert(id($0)).inserted }
    }

    public static func options(candidates: [CalendarEventRef]) -> [EventChoice] {
        distinct(candidates, id: \.id).map(EventChoice.event) + [.noEvent]
    }

    public func label(time: (Date) -> String) -> String {
        switch self {
        case .event(let event): return "\(time(event.start))–\(time(event.end)) · \(event.title)"
        case .noEvent: return L10n.text("Another call (no calendar event)")
        }
    }

    public static func untitled(app: String?, start: Date, time: (Date) -> String) -> String {
        "\(app ?? L10n.text("Meeting")) \(time(start))"
    }
}

extension MeetingMeta {
    public static func reassigned(_ meta: [String: Any], title: String, event: [String: Any]?) -> [String: Any] {
        var changed = meta
        changed["title"] = title
        changed["title_source"] = event != nil ? "calendar" : "app"
        changed["participants"] = event?["participants"] as? [String] ?? []
        if let event { changed["event"] = event } else { changed.removeValue(forKey: "event") }
        return changed
    }
}

extension Before {
    public static func cleared(_ data: Data?) -> Data? {
        guard data != nil else { return nil }
        let empty: [String: Any] = [
            "ok": true, "brief_md": "", "goals": [], "ai": false, "previous": [], "open_tasks": [],
        ]
        return try? JSONSerialization.data(withJSONObject: empty, options: [.sortedKeys])
    }
}
