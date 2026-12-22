import Foundation
import TacitoCore

@MainActor
final class MainModel: ObservableObject {
    @Published var state: AppState = .listening
    @Published var detail = ""
    @Published var time = ""
    @Published var canRecord = true
    @Published var recent: [SearchResult] = []
    @Published var permissions: [PermissionRow] = []
    @Published var openAtLogin = false
    @Published var loginAvailable = true
    @Published var error = ""
    @Published var importNotice: ImportNotice?
    @Published var withScreen = false
    @Published var openNotesOnRecord = true
    @Published var section: MainSection = .home {
        didSet { if section != oldValue, section != .meetings { opened = nil } }
    }
    @Published var opened: String? {
        didSet {
            guard opened != oldValue else { return }
            leaveMeeting()
            if importNotice?.kind == .done { importNotice = nil }
        }
    }
    @Published var assistantOpen = true {
        didSet { if remembersAssistant { Preferences.assistantOpen = assistantOpen } }
    }
    var remembersAssistant = false
    @Published var searchRequest = 0
    @Published var connections: ConnectionsResponse?
    @Published var upcoming: [DayEvent] = []
    @Published var userName = ""
    @Published var searchQuery = ""
    @Published var results: [SearchResult]?
    @Published var searching = false
    @Published var searchError = ""
    @Published var backgroundTranscription = true
    @Published var showLiveTranscript = false
    @Published var plugins: [PluginInfo] = []
    @Published var invalidPlugins: [InvalidPlugin] = []
    @Published var pluginsSDK = true
    @Published var pluginsError = ""
    @Published var pluginsChangeError = ""
    @Published var reviewing: String?
    @Published var recordingsFolder = ""
    @Published var pythonPath = ""
    let people: PeopleModel
    let meeting = MeetingDetailModel()
    let assistant = AssistantModel()
    let dictionary = DictionaryModel()
    let settings = SettingsModel()

    init(people: PeopleModel) { self.people = people }

    var record: () -> Void = {}
    var stop: () -> Void = {}
    var search: () -> Void = {}
    var searchText: (String) -> Void = { _ in }
    var openFolder: () -> Void = {}
    var openMeeting: (SearchResult) -> Void = { _ in }
    var openVoices: (SearchResult) -> Void = { _ in }
    var openFolderPath: (String) -> Void = { _ in }
    var copyRecordingNotice: () -> Void = {}
    var refreshUpcoming: () -> Void = {}
    var leaveMeeting: () -> Void = {}
    var refreshConnections: () -> Void = {}
    var setLoginItem: (Bool) -> Void = { _ in }
    var quit: () -> Void = {}
    var dismissError: () -> Void = {}
    var importMeetings: ([URL]) -> Void = { _ in }
    var newNote: () -> Void = {}
    var openNotes: () -> Void = {}
    var setScreen: (Bool) -> Void = { _ in }
    var setOpenNotes: (Bool) -> Void = { _ in }
    var setBackgroundTranscription: (Bool) -> Void = { _ in }
    var setTranscription: (Bool) -> Void = { _ in }
    var loadPlugins: () -> Void = {}
    var enablePlugin: (PluginInfo) -> Void = { _ in }
    var disablePlugin: (String) -> Void = { _ in }
    var setPluginConfig: (String, String, String?) -> Void = { _, _, _ in }

    var recording: Bool { state == .recording }

    func openPermissions() {
        section = .settings
        settings.page = .permissions
    }
    var missingPermission: Bool { permissions.contains { $0.state == .denied || $0.state == .undecided || $0.warning } }
}
