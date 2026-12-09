enum LegacyConfig {
    static let directory = "~/.config/reuniones"

    static var defaults: [String: Any] {
        [
            "meetings_dir": "~/Recordings/meetings", "me": "Yo", "others": "Otros", "room": "Sala", "language": "es",
            "ignored_calendars": ["cumpleaños", "birthdays", "festivos", "holidays"],
        ]
    }
}
