import AppKit
import SwiftUI
import TacitoCore
import TacitoSystem

@MainActor
final class Notebook: NSObject, NSWindowDelegate {
    var panel: FloatingPanel?
    var editor: NotesEditor!
    var layout: NotebookLayout?
    let model = PanelModel()
    lazy var controller = PanelController(model: model)
    lazy var passiveLive = PassiveLive(model: model)
    private(set) var notesStore: NotesStore? {
        didSet {
            model.notesProblem = notesStore?.problem?.text
            notesStore?.onProblem = { [weak self] in self?.model.notesProblem = $0?.text }
            guard let folder else { return }
            notesStore?.recordedSeconds = { [weak self] in self?.recordedSeconds(folder) }
        }
    }
    private(set) var recording = false
    private(set) var loose = false
    private(set) var title = ""
    private(set) var seconds: Double = 0
    let captureMode: Bool
    var live: LiveProcess? {
        didSet { passiveLive.live = live }
    }
    var showTranscript = false {
        didSet {
            passiveLive.showTranscript = showTranscript
            if showTranscript, recording, let folder { passiveLive.refreshSegments(folder) }
            paint()
        }
    }
    var recordedSeconds: (URL) -> Double? = { _ in nil }
    var onChanged: ((URL) -> Void)?
    var onEmptyLooseNote: ((URL) -> Void)?
    static let hiddenKey = "notesHiddenWhenSharing"

    init(capture: Bool = false) {
        self.captureMode = capture
        super.init()
        _ = controller
        model.onTab = { [weak self] tab in self?.show(tab) }
        model.onCapture = { [weak self] in self?.captureRegion() }
        model.onToggleSharing = { [weak self] in self?.toggleVisibility() }
        model.onClose = { [weak self] in self?.hide() }
        model.onQuery = { [weak self] mode, question in self?.query(mode, question) }
        model.onInsert = { [weak self] answer in self?.insert(answer) ?? false }
        model.onInsertFromPanel = { [weak self] item, group in
            self?.insert(quote: LivePanel.quote(item, group: group)) ?? false
        }
        model.onOpenFolder = { [weak self] in
            if let folder = self?.folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
        }
        model.onOpenTranscript = { [weak self] in
            guard let folder = self?.folder else { return }
            NSWorkspace.shared.open(folder.appendingPathComponent(MeetingFiles.transcriptMarkdown))
        }
    }

    var visible: Bool { panel?.isVisible ?? false }
    var folder: URL? { notesStore?.folder }
    var hasContent: Bool { notesStore?.hasContent ?? false }
    var window: NSWindow? { panel }

    func open(folder: URL, title: String, start: Date, recording: Bool, loose: Bool, show: Bool = true) {
        let fresh = notesStore?.folder.standardizedFileURL != folder.standardizedFileURL
        if fresh {
            drop()
            let store = NotesStore(folder: folder, start: start)
            notesStore = store
            prepare()
            editor.load(markdown: store.text, folder: folder)
            Log.write("notes: opening \(folder.lastPathComponent)\(loose ? " (loose note)" : "")")
        }
        self.title = title
        self.recording = recording
        self.loose = loose
        if fresh {
            model.thinking = nil
            model.liveError = nil
            model.insertedAnswers = []
            model.question = ""
            model.answers = []
            reloadLive()
            model.tab = Tabs.initial(recording: recording, hasSummary: hasSummary)
        }
        paint()
        if show { self.show() }
    }

    func switchTo(recordingFolder: URL, title: String, start: Date) -> Bool {
        guard let store = notesStore,
            LooseNote.joinsRecording(
                loose: loose, hasContent: store.hasContent, noteStart: store.start, recordingStart: start),
            let updated = store.moveTo(recordingFolder, start: start)
        else { return false }
        let old = store.folder
        notesStore = updated
        self.title = title
        recording = true
        loose = false
        editor.load(markdown: updated.text, folder: recordingFolder)
        reloadLive()
        paint()
        Log.write("notes: loose note \(old.lastPathComponent) moves to recording \(recordingFolder.lastPathComponent)")
        onEmptyLooseNote?(old)
        return true
    }

    func eventChanged(folder changed: URL, title: String) {
        guard folder == changed else { return }
        self.title = title
        let kept = controller.editedGoals
        controller.load(changed, fresh: true)
        if let kept { controller.saveGoals(kept) }
        paint()
    }

    func recordingFinished(remainsAsNote: Bool = false) {
        recording = false
        controller.heartbeat(Date(), recording: false)
        if remainsAsNote { loose = true }
        paint()
    }

    func drop() {
        guard let store = notesStore else { return }
        store.saveNow()
        switch LooseNote.closing(loose: loose, hasContent: store.hasContent, changed: store.changed) {
        case .deleteEmpty: onEmptyLooseNote?(store.folder)
        case .announceChange:
            onChanged?(store.folder)
            store.markWarned()
        case .keep: break
        }
        notesStore = nil
        controller.drop()
        passiveLive.drop()
    }

    var hasSummary: Bool { model.summary != nil || model.meetingSummary != nil }

    func refresh() {
        reloadLive()
        paint()
    }

    func show() {
        guard let panel else { return }
        if !panel.isVisible {
            reloadLive()
            paint()
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = 1
            }
        }
        panel.makeKey()
        if model.tab == .notes { panel.makeFirstResponder(editor) }
    }

    func hide() {
        panel?.orderOut(nil)
        guard let store = notesStore else { return }
        store.saveNow()
        if store.changed && store.hasContent {
            onChanged?(store.folder)
            store.markWarned()
        }
    }

    func toggle() { visible ? hide() : show() }

    func close() {
        panel?.orderOut(nil)
        notesStore = nil
        controller.drop()
        passiveLive.drop()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    func update(seconds: Double) {
        self.seconds = seconds
        if visible && recording { model.seconds = seconds }
        controller.heartbeat(Date(), recording: recording)
        passiveLive.heartbeat(Date())
    }
}
