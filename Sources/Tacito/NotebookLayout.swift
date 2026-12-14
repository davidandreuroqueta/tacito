import AppKit
import SwiftUI
import TacitoCore

@MainActor
struct NotebookLayout {
    let notes: NSScrollView
    let live: NSView
    let after: NSView
    let before: NSView
    let transcript: NSView

    init(model: PanelModel, editor: NotesEditor) {
        notes = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 500))
        notes.hasVerticalScroller = true
        editor.frame = NSRect(
            origin: .zero, size: NSSize(width: notes.contentSize.width, height: editor.frame.height))
        notes.documentView = editor
        notes.drawsBackground = true
        notes.backgroundColor = .white
        notes.borderType = .noBorder
        live = Self.tab(LiveView(model: model))
        after = Self.tab(AfterView(model: model))
        before = Self.tab(BeforeView(model: model))
        transcript = Self.tab(TranscriptView(model: model))
    }

    private static func tab(_ view: some View) -> NSView {
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        return host
    }

    func show(_ tab: NotesTab) {
        notes.isHidden = tab != .notes
        live.isHidden = tab != .live
        after.isHidden = tab != .after
        before.isHidden = tab != .before
        transcript.isHidden = tab != .transcript
    }

    func install(in panel: NSPanel, model: PanelModel) {
        let root = Self.root()
        panel.contentView = root
        let header = NSHostingView(rootView: PanelHeader(model: model))
        let footer = NSHostingView(rootView: PanelFooter(model: model))
        header.sizingOptions = [.intrinsicContentSize]
        footer.sizingOptions = [.intrinsicContentSize]
        let body = makeBody()
        let topRule = Self.rule()
        let bottomRule = Self.rule()
        let footerBackground = NSView()
        footerBackground.wantsLayer = true
        footerBackground.layer?.backgroundColor = NSColor.white.cgColor
        let stack: [NSView] = [header, topRule, body, bottomRule, footerBackground, footer]
        for view in stack {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        var constraints: [NSLayoutConstraint] = stack.flatMap {
            [
                $0.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                $0.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ]
        }
        constraints += [
            header.topAnchor.constraint(equalTo: root.topAnchor),
            topRule.topAnchor.constraint(equalTo: header.bottomAnchor),
            topRule.heightAnchor.constraint(equalToConstant: 1),
            body.topAnchor.constraint(equalTo: topRule.bottomAnchor),
            bottomRule.topAnchor.constraint(equalTo: body.bottomAnchor),
            bottomRule.heightAnchor.constraint(equalToConstant: 1),
            footer.topAnchor.constraint(equalTo: bottomRule.bottomAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            footerBackground.topAnchor.constraint(equalTo: footer.topAnchor),
            footerBackground.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ]
        NSLayoutConstraint.activate(constraints)
        header.setContentHuggingPriority(.required, for: .vertical)
        footer.setContentHuggingPriority(.required, for: .vertical)
    }

    private static func root() -> NSView {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Brand.background.cgColor
        root.layer?.cornerRadius = Brand.Radius.panel
        root.layer?.cornerCurve = .continuous
        root.layer?.masksToBounds = true
        root.layer?.borderWidth = 0.5
        root.layer?.borderColor = Brand.ink.withAlphaComponent(0.14).cgColor
        return root
    }

    private static func rule() -> NSView {
        let rule = NSView()
        rule.wantsLayer = true
        rule.layer?.backgroundColor = Brand.ink.withAlphaComponent(0.07).cgColor
        return rule
    }

    private func makeBody() -> NSView {
        let body = NSView()
        body.wantsLayer = true
        body.layer?.backgroundColor = NSColor.white.cgColor
        for view in [notes, live, after, before, transcript] {
            view.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: body.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: body.trailingAnchor),
                view.topAnchor.constraint(equalTo: body.topAnchor),
                view.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            ])
        }
        return body
    }
}
