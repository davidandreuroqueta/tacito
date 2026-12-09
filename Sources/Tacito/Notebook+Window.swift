import AppKit
import TacitoCore

extension Notebook {
    func prepare() {
        guard panel == nil else { return }
        let panel = FloatingPanel.notes()
        panel.delegate = self
        panel.onClose = { [weak self] in self?.hide() }
        panel.sharingType =
            UserDefaults.standard.object(forKey: Notebook.hiddenKey) as? Bool == false ? .readOnly : .none
        editor = makeEditor()
        let layout = NotebookLayout(model: model, editor: editor)
        layout.install(in: panel, model: model)
        self.layout = layout

        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrame(
                NSRect(x: screen.maxX - 412, y: screen.maxY - 600 - 140, width: 400, height: 600), display: false)
        }
        if !captureMode { panel.setFrameAutosaveName("NotesPanel") }
        self.panel = panel
        show(model.tab)
    }

    func makeEditor() -> NotesEditor {
        let editor = NotesEditor.create()
        editor.onImage = { [weak self] image in
            guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                let png = bitmap.representation(using: .png, properties: [:])
            else { return nil }
            return self?.notesStore?.saveScreenshot(png: png)
        }
        editor.onChange = { [weak self] markdown in self?.notesStore?.textChanged(markdown) }
        editor.times = { [weak self] in self?.notesStore?.marks.times ?? [] }
        editor.timeFormat = { [weak self] offset in
            guard let self, self.loose, let store = self.notesStore else { return Notes.timestamp(offset) }
            return store.start.addingTimeInterval(offset).formatted(date: .omitted, time: .shortened)
        }
        return editor
    }

    func show(_ tab: NotesTab) {
        guard panel != nil, let layout else { return }
        layout.show(tab)
        if tab == .notes, panel?.isKeyWindow == true { panel?.makeFirstResponder(editor) }
        model.footerNotice = nil
    }

    func paint() {
        guard let panel else { return }
        model.state = recording ? .recording : (loose ? .loose : .finished)
        model.title = title
        model.seconds = seconds
        model.hiddenWhenSharing = panel.sharingType == .none
        let visibleTabs = Tabs.visible(
            recording: recording, hasAnswers: !model.answers.isEmpty || model.thinking != nil,
            hasSummary: hasSummary, withEvent: controller.withEvent, transcript: showTranscript)
        if model.tabs != visibleTabs { model.tabs = visibleTabs }
        let corrected = Tabs.correct(model.tab, visible: visibleTabs)
        if corrected != model.tab { model.tab = corrected }
        panel.title = title.isEmpty ? L10n.text("Notes") : L10n.text("Notes · %@", title)
        editor.needsDisplay = true
    }

    func toggleVisibility() {
        guard let panel else { return }
        panel.sharingType = panel.sharingType == .none ? .readOnly : .none
        UserDefaults.standard.set(panel.sharingType == .none, forKey: Notebook.hiddenKey)
        paint()
    }

    func captureRegion() {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            model.footerNotice = L10n.text("No screen recording permission: use ⌃⇧⌘4 and paste with ⌘V")
            return
        }
        ScreenRegionCapture.run { [weak self] image in
            guard let self else { return }
            self.model.tab = .notes
            self.show()
            self.editor.insertImage(image)
        }
    }
}
