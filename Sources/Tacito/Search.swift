import AppKit
import SwiftUI
import TacitoCore

@MainActor
final class SearchModel: ObservableObject {
    @Published var query = ""
    @Published var results: [SearchResult] = []
    @Published var state = ""
    let commands: PipelineCommands
    var openVoices: (SearchResult) -> Void = { _ in }
    init(commands: PipelineCommands) { self.commands = commands }

    func search() {
        let text = query.trimmingCharacters(in: .whitespaces)
        state = L10n.text("Searching…")
        let show: @MainActor @Sendable (Result<[SearchResult], CommandFailure>) -> Void = { [weak self] found in
            self?.show(found, listing: text.isEmpty)
        }
        if text.isEmpty { commands.list(50, then: show) } else { commands.search(text, then: show) }
    }

    private func show(_ found: Result<[SearchResult], CommandFailure>, listing: Bool) {
        switch found {
        case .failure(let failure):
            results = []
            state = L10n.text("The search failed: %@", failure.message)
        case .success(let meetings):
            results = meetings
            state =
                meetings.isEmpty
                ? (listing ? L10n.text("No meetings in the index yet") : L10n.text("No results"))
                : L10n.text("%lld meetings found", meetings.count)
        }
    }

    func open(_ meeting: SearchResult) {
        let transcript = URL(fileURLWithPath: meeting.folder).appendingPathComponent(MeetingFiles.transcriptMarkdown)
        NSWorkspace.shared.open(
            FileManager.default.fileExists(atPath: transcript.path) ? transcript : URL(fileURLWithPath: meeting.folder))
    }
}

struct SearchView: View {
    @ObservedObject var model: SearchModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(
                L10n.text("Search titles, participants and transcripts (e.g. “modified duration”)"),
                text: $model.query
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit { model.search() }
            Text(model.state).font(.caption).foregroundStyle(.secondary)
            List(model.results) { meeting in row(meeting) }
        }
        .padding(12)
        .frame(minWidth: 560, minHeight: 420)
        .onAppear { model.search() }
    }

    private func row(_ meeting: SearchResult) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(meeting.title).font(.headline)
                Spacer()
                Text(meeting.date).font(.caption).foregroundStyle(.secondary)
            }
            Text(
                [
                    meeting.app, meeting.durationMin.map { L10n.text("%lld min", $0) },
                    (meeting.participants ?? []).prefix(4).joined(separator: ", "),
                ]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            )
            .font(.caption).foregroundStyle(.secondary)
            if let snippet = meeting.snippet, !snippet.isEmpty { Text(snippet).font(.callout).lineLimit(2) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.open(meeting) }
        .contextMenu {
            Button(L10n.text("Open transcript")) { model.open(meeting) }
            if meeting.hasVoices { Button(L10n.text("Voices…")) { model.openVoices(meeting) } }
            Button(L10n.text("Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: meeting.folder)])
            }
        }
    }
}

@MainActor
final class SearchWindow {
    private var window: NSWindow?
    let model: SearchModel
    init(commands: PipelineCommands) { model = SearchModel(commands: commands) }

    func show() {
        if window == nil {
            let newWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            newWindow.title = L10n.text("Search meetings")
            newWindow.contentViewController = NSHostingController(rootView: SearchView(model: model))
            newWindow.isReleasedWhenClosed = false
            newWindow.appearance = NSAppearance(named: .aqua)
            newWindow.center()
            window = newWindow
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
