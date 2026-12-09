import Foundation

public struct Config: Codable, Equatable, Sendable {
    public var meetingsDir: String
    public var apps: [MeetingApp]
    public var detectAfterSeconds: Double
    public var endAfterSeconds: Double
    public var maxHours: Double
    public var minSeconds: Double
    public var prompt: PromptMode
    public var systemAudio: SystemAudioScope
    public var useCalendar: Bool
    public var calendarMarginMin: Double
    public var ignoredCalendars: [String]
    public var python: String
    public var useMeetingMicrophone: Bool
    public var live: LiveConfig
    public var me: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case meetingsDir = "meetings_dir"
        case apps
        case detectAfterSeconds = "detect_after_s"
        case endAfterSeconds = "end_after_s"
        case maxHours = "max_hours"
        case minSeconds = "min_seconds"
        case prompt
        case systemAudio = "system_audio"
        case useCalendar = "use_calendar"
        case calendarMarginMin = "calendar_margin_min"
        case ignoredCalendars = "ignored_calendars"
        case python
        case useMeetingMicrophone = "use_meeting_microphone"
        case live
        case me
    }

    public static let `default` = Config(
        meetingsDir: "~/Documents/Tacito",
        apps: [
            MeetingApp(name: "Teams", bundles: ["com.microsoft.teams2", "com.microsoft.teams"]),
            MeetingApp(name: "Zoom", bundles: ["us.zoom.xos", "us.zoom"]),
            MeetingApp(name: "Slack", bundles: ["com.tinyspeck.slackmacgap"]),
            MeetingApp(name: "Webex", bundles: ["com.cisco.webexmeetingsapp", "com.webex.meetingmanager"]),
            MeetingApp(name: "FaceTime", bundles: ["com.apple.FaceTime"]),
            MeetingApp(
                name: "Browser",
                bundles: [
                    "com.google.Chrome", "com.apple.Safari", "com.apple.WebKit",
                    "company.thebrowser.Browser", "com.microsoft.edgemac",
                    "org.mozilla.firefox", "com.brave.Browser",
                ], browser: true),
        ],
        detectAfterSeconds: 5,
        endAfterSeconds: 20,
        maxHours: 4,
        minSeconds: 30,
        prompt: .auto,
        systemAudio: .app,
        useCalendar: true,
        calendarMarginMin: 10,
        ignoredCalendars: ["birthdays", "holidays"],
        python: "",
        useMeetingMicrophone: true,
        live: .default,
        me: "Me"
    )

    public init(
        meetingsDir: String, apps: [MeetingApp], detectAfterSeconds: Double, endAfterSeconds: Double,
        maxHours: Double, minSeconds: Double, prompt: PromptMode, systemAudio: SystemAudioScope, useCalendar: Bool,
        calendarMarginMin: Double, ignoredCalendars: [String], python: String,
        useMeetingMicrophone: Bool, live: LiveConfig = .default, me: String = "Me"
    ) {
        self.meetingsDir = meetingsDir
        self.apps = apps
        self.detectAfterSeconds = detectAfterSeconds
        self.endAfterSeconds = endAfterSeconds
        self.maxHours = maxHours
        self.minSeconds = minSeconds
        self.prompt = prompt
        self.systemAudio = systemAudio
        self.useCalendar = useCalendar
        self.calendarMarginMin = calendarMarginMin
        self.ignoredCalendars = ignoredCalendars
        self.python = python
        self.useMeetingMicrophone = useMeetingMicrophone
        self.live = live
        self.me = me
    }

    public init(from decoder: Decoder) throws {
        let keys = ConfigKeyReader(try decoder.container(keyedBy: CodingKeys.self), decoder: decoder)
        meetingsDir = keys.value(.meetingsDir, \.meetingsDir)
        apps = keys.value(.apps, \.apps)
        detectAfterSeconds = keys.value(.detectAfterSeconds, \.detectAfterSeconds)
        endAfterSeconds = keys.value(.endAfterSeconds, \.endAfterSeconds)
        maxHours = keys.value(.maxHours, \.maxHours)
        minSeconds = keys.value(.minSeconds, \.minSeconds)
        prompt = keys.choice(.prompt, \.prompt)
        systemAudio = keys.choice(.systemAudio, \.systemAudio)
        useCalendar = keys.value(.useCalendar, \.useCalendar)
        calendarMarginMin = keys.value(.calendarMarginMin, \.calendarMarginMin)
        ignoredCalendars = keys.value(.ignoredCalendars, \.ignoredCalendars)
        python = keys.value(.python, \.python)
        useMeetingMicrophone = keys.value(.useMeetingMicrophone, \.useMeetingMicrophone)
        live = keys.value(.live, \.live)
        me = keys.value(.me, \.me)
    }

    public static var path: String { ConfigFiles.path("config.json") }
    public static var legacyPath: String { ConfigFiles.legacyPath("config.json") }

    public func pipelineProblem(isExecutable: (String) -> Bool = FileManager.default.isExecutableFile) -> Phrase? {
        let interpreter = expand(python.trimmingCharacters(in: .whitespaces))
        if interpreter.isEmpty { return L10n.phrase("The pipeline environment is missing: run scripts/build-app.sh") }
        if !isExecutable(interpreter) {
            return L10n.phrase("The pipeline Python cannot run (%@): run scripts/build-app.sh", interpreter)
        }
        return nil
    }

    public func expand(_ path: String) -> String { NSString(string: path).expandingTildeInPath }
    public var expandedMeetingsDir: String { expand(meetingsDir) }

    public func app(for bundle: String) -> MeetingApp? { apps.first { $0.contains(bundle: bundle) } }
}
