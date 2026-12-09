import AVFoundation
import CoreGraphics
import EventKit
import Foundation
import TacitoCore

enum PermissionRows {
    private static func privacy(_ anchor: String) -> URL {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?" + anchor)!
    }

    static func pipeline(_ note: String) -> PermissionRow {
        PermissionRow(
            id: "pipeline", name: "Pipeline", symbol: "terminal",
            purpose: L10n.text("Transcription, summaries and search"), state: .denied, note: note,
            settings: URL(fileURLWithPath: ConfigFiles.readable(Config.path, legacy: Config.legacyPath)))
    }

    static func microphone(_ status: AVAuthorizationStatus) -> PermissionRow {
        let state: PermissionState
        switch status {
        case .authorized: state = .allowed
        case .notDetermined: state = .undecided
        default: state = .denied
        }
        return PermissionRow(
            id: "microphone", name: L10n.text("Microphone"), symbol: "mic",
            purpose: L10n.text("Your voice (“me” track)"), state: state, settings: privacy("Privacy_Microphone"))
    }

    static func systemAudio(_ state: PermissionState, problem: String?) -> PermissionRow {
        PermissionRow(
            id: "audio", name: L10n.text("System audio"), symbol: "speaker.wave.2",
            purpose: L10n.text("What the others say (“others” track)"), state: state,
            note: problem.map { L10n.text("System audio only: %@", $0) }, settings: privacy("Privacy_AudioCapture"))
    }

    static func calendar(enabled: Bool) -> PermissionRow {
        var state = PermissionState.disabled
        if enabled {
            switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: state = .allowed
            case .notDetermined: state = .undecided
            default: state = .denied
            }
        }
        return PermissionRow(
            id: "calendar", name: L10n.text("Calendars"), symbol: "calendar",
            purpose: L10n.text("Meeting title and participants"), state: state, settings: privacy("Privacy_Calendars"))
    }

    static func notifications(_ state: PermissionState, isAlert: Bool) -> PermissionRow {
        var note: String?
        if state == .denied {
            note = L10n.text("Turn them on and choose the “Alerts” style")
        } else if state == .allowed && !isAlert {
            note = L10n.text("Change the style to “Alerts” so the question does not go away")
        }
        let bundle = Bundle.main.bundleIdentifier ?? "io.github.davidandreuroqueta.tacito"
        return PermissionRow(
            id: "notifications", name: L10n.text("Notifications"), symbol: "bell.badge",
            purpose: L10n.text("“Record this meeting?” and notices · Alerts style"), state: state, note: note,
            warning: state == .allowed && !isAlert,
            settings: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + bundle)!)
    }

    static func screen() -> PermissionRow {
        let state: PermissionState =
            CGPreflightScreenCaptureAccess() ? .allowed : (Preferences.withScreen ? .denied : .disabled)
        return PermissionRow(
            id: "screen", name: L10n.text("Screen recording"), symbol: "rectangle.dashed.badge.record",
            purpose: L10n.text("Only for “Audio + screen” and screenshots from the notes"), state: state,
            note: state == .denied
                ? L10n.text("Turn it on to record the screen (otherwise only audio is recorded)") : nil,
            settings: privacy("Privacy_ScreenCapture"))
    }
}
