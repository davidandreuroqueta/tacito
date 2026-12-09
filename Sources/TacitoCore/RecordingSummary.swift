import Foundation

public enum RecordingSummary {
    public static let screenCaptureKitSource = "ScreenCaptureKit"

    public static func incident(_ text: String, elapsed: Double) -> String {
        let seconds = max(0, Int(elapsed))
        return String(format: "%02d:%02d:%02d %@", seconds / 3600, seconds % 3600 / 60, seconds % 60, text)
    }

    public static func duration(tracks: [Double], wallClock: Double) -> Double { (tracks + [wallClock]).max() ?? 0 }

    public static func meetingAudio(tap: [String], screenCaptureKit: Bool) -> [String] {
        tap + (screenCaptureKit ? [screenCaptureKitSource] : [])
    }
}
