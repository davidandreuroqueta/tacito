import AppIntents

struct AppShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: RecordIntent(),
      phrases: [
        "Record with \(.applicationName)",
        "Start recording with \(.applicationName)",
        "Graba con \(.applicationName)",
        "Empieza a grabar con \(.applicationName)",
      ],
      shortTitle: "Record",
      systemImageName: "record.circle"
    )
  }
}
