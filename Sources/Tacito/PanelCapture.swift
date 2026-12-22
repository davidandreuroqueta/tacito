import AppKit
import TacitoCore
import TacitoSystem

@MainActor
enum PanelCapture {
    static func loadSourceTreeIcon() {
        guard Bundle.main.image(forResource: "AppIcon") == nil,
            let executable = Bundle.main.executableURL,
            let url = ResourceLocator.sourceTreeResource(named: "AppIcon.icns", from: executable),
            let image = NSImage(contentsOf: url)
        else { return }
        NSApp.applicationIconImage = image
    }

    static func run(in directory: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        if ProcessInfo.processInfo.environment["TACITO_CAPTURE_APPEARANCE"] == "dark" {
            app.appearance = NSAppearance(named: .darkAqua)
        }
        loadSourceTreeIcon()
        let destination = URL(fileURLWithPath: (directory as NSString).expandingTildeInPath)
        try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
            "tacito-capture-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }

        var produced: [String] = []
        let seconds = PanelScenario.recordedSeconds
        for scenario in PanelScenario.all {
            let folder = temporary.appendingPathComponent(scenario.name)
            prepare(folder, scenario)
            let notebook = Notebook(capture: true)
            notebook.showTranscript = scenario.transcript
            let start = Date().addingTimeInterval(-seconds)
            notebook.open(
                folder: folder,
                title: scenario.loose ? L10n.fixture("Note 11:20") : L10n.fixture("Acme product committee"),
                start: start, recording: scenario.recording, loose: scenario.loose, show: false)
            notebook.update(seconds: seconds)
            notebook.model.seconds = scenario.recording ? seconds : 0
            notebook.model.tab = scenario.tab
            scenario.adjust(notebook.model)
            guard let window = notebook.window else { continue }
            window.setContentSize(NSSize(width: 400, height: scenario.height))
            let png = destination.appendingPathComponent(scenario.name + ".png")
            if paint(window, in: png) { produced.append(png.path) }
            notebook.close()
        }
        let mainShots = MainWindowCapture.run(in: destination)
        produced += mainShots
        produced += PromptCapture.run(in: destination)
        for path in produced { print(path) }
        let expected = PanelScenario.all.count + MainWindowCapture.total + PromptCapture.total
        exit(produced.count == expected ? 0 : 1)
    }

    private static func prepare(_ folder: URL, _ scenario: PanelScenario) {
        try? FileManager.default.createDirectory(
            at: folder.appendingPathComponent(Live.folder), withIntermediateDirectories: true)
        if !scenario.notes.isEmpty { writeNotes(scenario.notes, in: folder) }
        if !scenario.answers.isEmpty {
            try? Data((scenario.answers.joined(separator: "\n") + "\n").utf8).write(
                to: folder.appendingPathComponent(Live.answersFile))
        }
        if let event = scenario.event { writeEvent(since: event.since, until: event.until, in: folder) }
        if let brief = scenario.brief {
            try? Data(brief.utf8).write(to: folder.appendingPathComponent(Before.fileName))
        }
        if let summaryJSON = scenario.summaryJSON {
            try? Data(summaryJSON.utf8).write(to: folder.appendingPathComponent(After.fileName))
            try? Data(L10n.fixture("# Committee\n").utf8).write(to: folder.appendingPathComponent("transcript.md"))
        }
        for (path, text) in scenario.files { try? Data(text.utf8).write(to: folder.appendingPathComponent(path)) }
        if let email = scenario.email {
            try? Data(email.utf8).write(to: folder.appendingPathComponent(After.emailFileName))
        }
        if let summary = scenario.summary {
            try? Data(summary.utf8).write(to: folder.appendingPathComponent(Live.summaryFile))
            try? Data(L10n.fixture("# Committee\n").utf8).write(to: folder.appendingPathComponent("transcript.md"))
        }
    }

    private static func writeNotes(_ notes: String, in folder: URL) {
        try? Data(notes.utf8).write(to: folder.appendingPathComponent(Notes.markdownFile))
        let lines = notes.components(separatedBy: "\n")
        var time = 130.0
        let times: [Double] = lines.map { line in
            if line.isEmpty { return ParagraphMarks.noTime }
            time += 95
            return time
        }
        try? ParagraphMarks(lines: lines, times: times).json().write(to: folder.appendingPathComponent(Notes.jsonFile))
    }

    private static func writeEvent(since: Double, until: Double, in folder: URL) {
        let now = Date()
        let event = MeetingMeta.event(
            id: "capture", title: L10n.fixture("Acme product committee"),
            start: Archive.iso.string(from: now.addingTimeInterval(-since * 60)),
            end: Archive.iso.string(from: now.addingTimeInterval(until * 60)),
            participants: [], calendar: "", organizer: nil, url: nil,
            attendees: [
                Attendee(name: "Alice Martin", email: "alice.martin@globex.example"),
                Attendee(name: "Bob Chen", email: "bob.chen@acme.example"),
                Attendee(name: "Sam Taylor", email: "sam.taylor@acme.example"),
            ])
        let meta: [String: Any] = [
            "title": L10n.fixture("Acme product committee"), "event": event,
            "start": Archive.iso.string(from: now.addingTimeInterval(-PanelScenario.recordedSeconds)),
        ]
        try? Archive.write(meta, in: folder)
    }

    static func paint(_ window: NSWindow, in url: URL) -> Bool {
        guard let view = window.contentView else { return false }
        for _ in 0..<4 {
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        }
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }
}
