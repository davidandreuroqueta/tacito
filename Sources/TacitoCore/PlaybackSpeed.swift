import Foundation

public enum PlaybackSpeed: Double, CaseIterable, Sendable {
    case slow = 0.75
    case normal = 1
    case brisk = 1.25
    case fast = 1.5
    case faster = 1.75
    case double = 2

    public var label: String {
        let locale = Locale(identifier: L10n.language ?? Locale.preferredLanguages.first ?? "en")
        return rawValue.formatted(.number.precision(.fractionLength(0...2)).locale(locale)) + "×"
    }
}
