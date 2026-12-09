import Foundation

public enum PermissionState: Equatable {
    case allowed
    case denied
    case undecided
    case disabled

    public var missing: Bool { self == .denied || self == .undecided }
}

public enum WindowRules {
    public static func showAtLaunch(firstTime: Bool, permissions: [PermissionState], sessionLaunch: Bool) -> Bool {
        if firstTime || permissions.contains(where: { $0.missing }) { return true }
        return !sessionLaunch
    }

    public static func barText(recording: Bool, seconds: Double) -> String {
        guard recording else { return "" }
        return duration(seconds)
    }

    public static func duration(_ seconds: Double) -> String {
        let totalSeconds = max(0, Int(seconds))
        return totalSeconds >= 3600
            ? String(format: "%d:%02d:%02d", totalSeconds / 3600, totalSeconds % 3600 / 60, totalSeconds % 60)
            : String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}
