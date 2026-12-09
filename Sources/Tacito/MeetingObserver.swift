import AppKit
import CoreAudio
import Foundation
import TacitoCore

@MainActor
struct MeetingObserver {
    let context: AppContext

    private var config: Config { context.config }

    func observe() -> Observation {
        let processes = CA.processes()
        var withMicrophone = appsUsingTheMicrophone(processes)
        let running = runningMeetingApps()
        if processes.isEmpty, !context.recorder.recording, let input = CA.defaultInput, CA.inUse(input) {
            withMicrophone = running.filter { name in !(config.apps.first { $0.name == name }?.browser ?? false) }
        }
        let browsers = Set(config.apps.filter { $0.browser }.map { $0.name })
        let browserMeeting = !withMicrophone.intersection(browsers).isEmpty && browserHasAMeeting()
        return Observation(
            now: Date(), withMic: withMicrophone, running: running, meetingHint: browserMeeting, browsers: browsers,
            event: newEventWhileRecording())
    }

    func microphoneOf(app: String?) -> AudioDeviceID? {
        guard config.useMeetingMicrophone, let app, let meetingApp = config.apps.first(where: { $0.name == app })
        else { return nil }
        for process in CA.processes() where process.microphone && meetingApp.contains(bundle: process.bundle) {
            if let device = CA.inputsOf(process: process.id).first(where: {
                CA.hasInput($0) && CA.transport($0) != .aggregate
            }) {
                return device
            }
        }
        return nil
    }

    private func appsUsingTheMicrophone(_ processes: [CA.AudioProcess]) -> Set<String> {
        let ownPID = getpid()
        return Set(
            processes.filter { $0.microphone && $0.pid != ownPID }.compactMap { config.app(for: $0.bundle)?.name })
    }

    private func runningMeetingApps() -> Set<String> {
        Set(
            NSWorkspace.shared.runningApplications.compactMap { running in
                running.bundleIdentifier.flatMap { config.app(for: $0)?.name }
            })
    }

    private func browserHasAMeeting() -> Bool {
        let calendarSaysSo =
            config.useCalendar
            && context.calendar.hasVideoMeeting(
                marginMinutes: config.calendarMarginMin, ignored: config.ignoredCalendars)
        return calendarSaysSo || meetingWindowIsOpen()
    }

    private func meetingWindowIsOpen() -> Bool {
        guard CGPreflightScreenCaptureAccess(),
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return false }
        return windows.contains { window in
            let name = (window[kCGWindowName as String] as? String ?? "").lowercased()
            return name.hasPrefix("meet -") || name.contains("google meet") || name.contains("zoom meeting")
                || name.contains("| microsoft teams")
        }
    }

    private func newEventWhileRecording() -> CalendarEventRef? {
        let machine = context.machine
        guard context.recorder.recording, machine.phase == .recording, config.useCalendar, machine.app != nil,
            let start = machine.recordingStart
        else { return nil }
        return context.calendar.newEvent(
            marginMinutes: config.calendarMarginMin, ignored: config.ignoredCalendars,
            excluded: machine.recordingEvent?.id, after: start)?.reference
    }
}
