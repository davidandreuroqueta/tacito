import AppKit
import SwiftUI
import TacitoCore

@MainActor
enum MainWindowCapture {
    static let total = 11

    static func run(in destination: URL) -> [String] {
        let today = Before.iso(Date(), timeZone: .current).prefix(10)
        var produced: [String] = []
        for (name, prepare) in scenarios(String(today)) {
            let people = PeopleModel()
            let model = MainModel(people: people)
            model.userName = "Sam Taylor"
            model.assistantOpen = false
            prepare(model)
            let approval = name.hasPrefix("24-")
            let connect = name.hasPrefix("25-")
            let size =
                connect
                ? NSSize(width: 540, height: 560)
                : (approval ? NSSize(width: 480, height: 620) : NSSize(width: 1440, height: 900))
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered,
                defer: false)
            window.appearance = NSAppearance(named: .aqua)
            if connect {
                window.contentView = NSHostingView(
                    rootView: ConnectAISheet(clients: AIClients.all(python: model.pythonPath), done: {}))
            } else {
                window.contentView =
                    approval
                    ? NSHostingView(rootView: PluginsOnly(model: model))
                    : NSHostingView(rootView: MainView(model: model))
            }
            let png = destination.appendingPathComponent(name + ".png")
            if PanelCapture.paint(window, in: png) { produced.append(png.path) }
        }
        return produced
    }

    private struct PluginsOnly: View {
        @ObservedObject var model: MainModel
        var body: some View {
            Form { PluginsSection(model: model) }
                .formStyle(.grouped).scrollContentBackground(.hidden)
                .background(Color.background).environment(\.colorScheme, .light)
        }
    }

    static func meeting(
        _ folder: String, _ title: String, _ date: String, _ minutes: Int?, _ people: Int
    ) -> SearchResult {
        SearchResult(
            folder: "/missing/meeting/" + folder, title: title, date: date, durationMin: minutes, app: "Teams",
            participants: (0..<people).map { "P\($0)" }, snippet: nil)
    }

    private static func list() -> [PersonEntry] {
        let participations = [
            IndexParticipation(
                date: "2026-12-02 10:00",
                participants: ["Alice Martin", "alice.martin@globex.example", "Bob Chen", "Sam Taylor"]),
            IndexParticipation(date: "2026-11-27 10:00", participants: ["Martin Alice (Globex)", "Dan Novak"]),
            IndexParticipation(date: "2026-11-18 10:00", participants: ["Alice Martin", "Carol Diaz", "Dan Novak"]),
        ]
        return People.select(
            index: participations, invited: ["Bob Chen"], known: ["Alice Martin", "Dan Novak"], me: "Sam")
    }

    private static func scenarios(_ today: String) -> [(String, (MainModel) -> Void)] {
        [
            (
                "16-main-meetings",
                { model in
                    model.section = .meetings
                    model.recent = WorkspaceCapture.recent(today)
                }
            ),
            ("26-main-home", { model in WorkspaceCapture.home(model, today) }),
            ("27-meeting-overview", { model in WorkspaceCapture.meeting(model, tab: .summary, chat: true) }),
            ("28-meeting-transcript", { model in WorkspaceCapture.meeting(model, tab: .transcript, chat: false) }),
            ("29-meeting-notes", { model in WorkspaceCapture.meeting(model, tab: .notes, chat: false) }),
            ("30-main-dictionary", WorkspaceCapture.dictionary),
            (
                "17-main-people",
                { model in
                    model.section = .people
                    model.people.all = list()
                }
            ),
            ("18-main-profile", prepareProfile),
            ("19-main-settings", prepareSettings),
            ("25-settings-connect-ai", { model in model.pythonPath = "/Users/you/tacito/pipeline/.venv/bin/python" }),
            (
                "24-settings-plugin-approval",
                { model in
                    model.section = .settings
                    model.plugins = plugins()
                    model.reviewing = "issue-keys"
                }
            ),
        ]
    }

    private static func prepareProfile(_ model: MainModel) {
        model.section = .people
        let alice = list().first { $0.name == "Alice Martin" }
        model.people.all = list()
        model.people.selected = alice
        model.people.embeddings = 6
        model.people.voice = ProfileVoice(
            folder: URL(fileURLWithPath: "/missing/meeting"),
            voice: Voice(
                id: "Speaker 1", track: "others", name: "Alice Martin", seconds: 300, sample: [10, 16]))
        model.people.profile = aliceProfile()
        model.people.withVoices = ["/x/1", "/x/2"]
        model.people.tasks = aliceTasks()
    }

    private static func aliceProfile() -> PersonProfile {
        PersonProfile(
            name: "Alice Martin", seenAs: ["Alice Martin", "Martin Alice (Globex)"],
            totalMeetings: 3, first: "2026-11-18T10:00:00+01:00", last: "2026-12-02T10:00:00+01:00",
            meetings: [
                PersonMeeting(
                    folder: "/x/1", date: "2026-12-02T10:00:00+01:00",
                    title: L10n.fixture("Acme product committee")),
                PersonMeeting(
                    folder: "/x/2", date: "2026-11-27T10:00:00+01:00",
                    title: L10n.fixture("Globex: usage report")),
                PersonMeeting(
                    folder: "/x/3", date: "2026-11-18T10:00:00+01:00",
                    title: L10n.fixture("Acme product committee")),
            ],
            openTasks: [])
    }

    private static func aliceTasks() -> [ProfileTask] {
        [
            ProfileTask(
                task: OpenTask(
                    text: L10n.fixture("Send Alice the final feature list"), owner: "Sam",
                    date: "2026-12-02",
                    title: L10n.fixture("Acme product committee"), folder: "/x/1"), number: 1),
            ProfileTask(
                task: OpenTask(
                    text: L10n.fixture("Confirm who pays for hosting"),
                    owner: "Alice",
                    date: "2026-11-18", title: L10n.fixture("Acme product committee"), folder: "/x/3"),
                number: nil),
        ]
    }

    private static func prepareSettings(_ model: MainModel) {
        model.section = .settings
        model.recordingsFolder = "/Users/you/Documents/Tacito"
        model.pythonPath = "/Users/you/tacito/pipeline/.venv/bin/python"
        model.plugins = plugins()
        model.backgroundTranscription = true
        let settings = URL(fileURLWithPath: "/")
        model.permissions = [
            PermissionRow(
                id: "microphone", name: L10n.text("Microphone"), symbol: "mic",
                purpose: L10n.text("Your voice (“me” track)"), state: .allowed, settings: settings),
            PermissionRow(
                id: "calendar", name: L10n.text("Calendars"), symbol: "calendar",
                purpose: L10n.text("Meeting title and participants"),
                state: .denied, settings: settings),
        ]
    }

    private static func plugins() -> [PluginInfo] {
        let json = #"""
            [{"name": "linear", "version": "0.1.0", "description": "\#(L10n.fixture("Send meeting tasks to Linear"))", "status": "enabled", "hash": "h1",
              "scopes": ["meeting.meta", "tasks"],
              "servers": [{"name": "linear", "kind": "http", "command": null, "url": "https://mcp.linear.app/mcp"}],
              "hooks": [{"event": "task.send", "index": 0, "kind": "mcp_tool", "label": "Linear", "server": "linear", "tool": "save_issue", "command": null}],
              "user_config": [{"key": "LINEAR_API_KEY", "type": "string", "title": "Linear API key", "description": null, "sensitive": true, "required": true, "set": true, "value": null},
                              {"key": "TEAM", "type": "string", "title": "\#(L10n.fixture("Team name or key for new issues"))", "description": null, "sensitive": false, "required": true, "set": true, "value": "ACME"}],
              "last_error": null},
             {"name": "issue-keys", "version": "0.1.0", "description": "\#(L10n.fixture("Shows a card when someone mentions an issue key such as ACME-12 during a meeting."))", "status": "disabled", "hash": "h2",
              "scopes": ["segments"],
              "servers": [{"name": "keys", "kind": "stdio", "command": "uv run --script ${PLUGIN_ROOT}/server.py", "url": null}],
              "hooks": [{"event": "live.segments", "index": 0, "kind": "mcp_tool", "label": null, "server": "keys", "tool": "card_for_key", "command": null}],
              "user_config": [], "last_error": null},
             {"name": "brief-to-file", "version": "0.1.0", "description": "\#(L10n.fixture("Writes the daily brief to brief.txt in the plugin's data folder."))", "status": "disabled", "hash": "h3",
              "scopes": ["summary"], "servers": [], 
              "hooks": [{"event": "brief.daily", "index": 0, "kind": "command", "label": null, "server": null, "tool": null, "command": "/usr/bin/env python3 ${PLUGIN_ROOT}/hook.py"}],
              "user_config": [],
              "last_error": null}]
            """#
        return (try? JSONDecoder().decode([PluginInfo].self, from: Data(json.utf8))) ?? []
    }
}
