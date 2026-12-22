import AppIntents
internal import ExpoAppIntents

struct RecordIntent: AppIntent {
  static let title: LocalizedStringResource = "Record a conversation"
  static let description = IntentDescription("Opens Tácito and starts to record.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    await AppIntentDispatcher.shared.dispatch(name: "record")
    return .result()
  }
}
