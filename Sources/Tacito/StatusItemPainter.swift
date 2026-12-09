import AppKit
import TacitoCore

@MainActor
final class StatusItemPainter {
    private let context: AppContext
    private(set) var item: NSStatusItem?

    private static let glyph: NSImage? = {
        guard let image = NSImage(named: "menubar-glyph") else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 18, height: 18)
        image.accessibilityDescription = "Tácito"
        return image
    }()

    init(context: AppContext) { self.context = context }

    func install(menu: NSMenu) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.imagePosition = .imageLeading
        item.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        item.autosaveName = "Tacito"
        item.menu = menu
        self.item = item
    }

    func paint() {
        guard let button = item?.button else { return }
        let recorder = context.recorder
        button.image =
            symbol().map { NSImage(systemSymbolName: $0, accessibilityDescription: "Tácito") }
            ?? StatusItemPainter.glyph
        button.contentTintColor = recorder.recording ? .systemRed : nil
        var text = WindowRules.barText(recording: recorder.recording, seconds: recorder.seconds)
        if recorder.recording, let remaining = context.countdown {
            text += L10n.text(" · stopping in %lld s", Int(remaining.rounded(.up)))
        }
        button.title = text.isEmpty ? "" : " " + text
        button.imagePosition = text.isEmpty ? .imageOnly : .imageLeading
    }

    private func symbol() -> String? {
        if context.recorder.recording { return "record.circle.fill" }
        if context.machine.phase == .asking { return "questionmark.circle" }
        if context.pipeline.busy { return "waveform.badge.ellipsis" }
        if context.pausedUntil != nil { return "pause.circle" }
        return StatusItemPainter.glyph == nil ? "waveform" : nil
    }
}
