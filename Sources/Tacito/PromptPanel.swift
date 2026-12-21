import AppKit
import TacitoCore

@MainActor
final class PromptPanel {
    var onRecord: ((Bool) -> Void)?
    var onIgnore: (() -> Void)?
    var onChoose: ((Int) -> Void)?
    private var window: NSPanel?
    private var subtitleLabel: NSTextField?
    private var detailLabel: NSTextField?
    private var choicePopUp: NSPopUpButton?
    private var timer: Timer?
    private var openAction: (() -> Void)?
    private var sendAction: ((Int) -> Void)?
    private let below: Bool
    init(below: Bool = false) { self.below = below }

    private func base(height: CGFloat) -> (NSPanel, NSView) {
        close()
        let width: CGFloat = 360
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.sharingType = .none
        let background = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.masksToBounds = true
        panel.contentView = background
        if let visible = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(
                NSPoint(x: visible.maxX - width - 12, y: visible.maxY - height - 10 - (below ? 162 : 0)))
        }
        return (panel, background)
    }

    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor = .labelColor)
        -> NSTextField
    {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        field.maximumNumberOfLines = 1
        return field
    }

    private func icon(_ symbol: String, color: NSColor) -> NSImageView {
        let imageView = NSImageView()
        imageView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 22, weight: .medium))
        imageView.contentTintColor = color
        return imageView
    }

    private func show(_ panel: NSPanel) {
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 1
        }
        window = panel
    }

    func showQuestion(title: String, subtitle: String, detail: String, choices: [String] = []) {
        let lift: CGFloat = choices.count > 1 ? 30 : 0
        let (panel, content) = base(height: 150 + lift)
        let iconView = icon("record.circle", color: .systemRed)
        iconView.frame = NSRect(x: 16, y: 106 + lift, width: 28, height: 28)
        let titleLabel = label(title, size: 13.5, weight: .semibold)
        titleLabel.frame = NSRect(x: 54, y: 116 + lift, width: 290, height: 18)
        let subtitleLabel = label(subtitle, size: 12, weight: .regular, color: .secondaryLabelColor)
        subtitleLabel.frame = NSRect(x: 54, y: 98 + lift, width: 290, height: 16)
        let detailLabel = label(detail, size: 11, weight: .regular, color: .tertiaryLabelColor)
        detailLabel.frame = NSRect(x: 54, y: 82 + lift, width: 290, height: 14)
        self.subtitleLabel = subtitleLabel
        self.detailLabel = detailLabel
        if lift > 0 { content.addSubview(choiceMenu(choices, frame: NSRect(x: 50, y: 76, width: 298, height: 24))) }
        let notes = NSButton(checkboxWithTitle: L10n.text("Open notes"), target: self, action: #selector(setNotes(_:)))
        notes.controlSize = .small
        notes.font = .systemFont(ofSize: 11.5)
        notes.state = Preferences.openNotes ? .on : .off
        notes.frame = NSRect(x: 54, y: 53, width: 160, height: 20)
        let ignore = NSButton(title: L10n.text("Ignore"), target: self, action: #selector(pressIgnore))
        ignore.bezelStyle = .rounded
        ignore.frame = NSRect(x: 54, y: 12, width: 78, height: 28)
        let audio = NSButton(title: L10n.text("Audio only"), target: self, action: #selector(pressAudio))
        audio.bezelStyle = .rounded
        audio.frame = NSRect(x: 136, y: 12, width: 92, height: 28)
        let screen = NSButton(title: L10n.text("With screen"), target: self, action: #selector(pressScreen))
        screen.bezelStyle = .rounded
        screen.frame = NSRect(x: 232, y: 12, width: 114, height: 28)
        let defaultMode = Preferences.withScreen ? screen : audio
        defaultMode.bezelColor = .systemRed
        defaultMode.keyEquivalent = "\r"
        for view in [iconView, titleLabel, subtitleLabel, detailLabel, notes, ignore, audio, screen] {
            content.addSubview(view)
        }
        show(panel)
    }

    private func choiceMenu(_ choices: [String], frame: NSRect) -> NSPopUpButton {
        let popUp = NSPopUpButton(frame: frame, pullsDown: false)
        popUp.controlSize = .small
        popUp.font = .systemFont(ofSize: 11.5)
        popUp.addItems(withTitles: choices)
        for (index, item) in popUp.itemArray.enumerated() { item.tag = index }
        popUp.selectItem(at: 0)
        popUp.toolTip = L10n.text("Which meeting is this? Pick another event or a call outside the calendar.")
        popUp.target = self
        popUp.action = #selector(pickChoice(_:))
        choicePopUp = popUp
        return popUp
    }

    var captureWindow: NSPanel? { window }

    func updateQuestion(subtitle: String, detail: String) {
        subtitleLabel?.stringValue = subtitle
        detailLabel?.stringValue = detail
    }

    func selectChoice(_ index: Int) { choicePopUp?.selectItem(withTag: index) }

    func showNotice(title: String, body: String, open: (() -> Void)?) {
        let (panel, content) = base(height: open == nil ? 66 : 92)
        let height = content.frame.height
        let iconView = icon("waveform", color: .controlAccentColor)
        iconView.frame = NSRect(x: 16, y: height - 44, width: 28, height: 28)
        let titleLabel = label(title, size: 13, weight: .semibold)
        titleLabel.frame = NSRect(x: 54, y: height - 32, width: 290, height: 18)
        let bodyLabel = label(body, size: 11.5, weight: .regular, color: .secondaryLabelColor)
        bodyLabel.frame = NSRect(x: 54, y: height - 50, width: 290, height: 16)
        for view in [iconView, titleLabel, bodyLabel] { content.addSubview(view) }
        if let open {
            openAction = open
            let openButton = NSButton(title: L10n.text("Open"), target: self, action: #selector(pressOpen))
            openButton.bezelStyle = .rounded
            openButton.frame = NSRect(x: 266, y: 10, width: 80, height: 26)
            content.addSubview(openButton)
        }
        show(panel)
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    func showFinished(title: String, body: String, sends: [String], onSend: @escaping (Int) -> Void) {
        let rows = finishedRows(sends)
        let (panel, content) = base(height: 66 + CGFloat(rows.count) * 32)
        let height = content.frame.height
        let iconView = icon("waveform", color: .controlAccentColor)
        iconView.frame = NSRect(x: 16, y: height - 44, width: 28, height: 28)
        let titleLabel = label(title, size: 13, weight: .semibold)
        titleLabel.frame = NSRect(x: 54, y: height - 32, width: 290, height: 18)
        let bodyLabel = label(body, size: 11.5, weight: .regular, color: .secondaryLabelColor)
        bodyLabel.frame = NSRect(x: 54, y: height - 50, width: 290, height: 16)
        for view in [iconView, titleLabel, bodyLabel] { content.addSubview(view) }
        sendAction = onSend
        for (row, buttons) in rows.enumerated() {
            var right: CGFloat = 346
            for button in buttons.reversed() {
                button.frame = NSRect(
                    x: right - button.frame.width, y: 10 + CGFloat(rows.count - 1 - row) * 32,
                    width: button.frame.width, height: 26)
                right -= button.frame.width + 6
                content.addSubview(button)
            }
        }
        show(panel)
    }

    private func finishedRows(_ sends: [String]) -> [[NSButton]] {
        var buttons = sends.enumerated().map { index, label in
            let button = NSButton(
                title: L10n.text("Send to %@", label), target: self, action: #selector(pressSend(_:)))
            button.tag = index
            return button
        }
        buttons.append(NSButton(title: L10n.text("Close"), target: self, action: #selector(pressClose)))
        var rows: [[NSButton]] = [[]]
        var used: CGFloat = 0
        for button in buttons {
            button.bezelStyle = .rounded
            button.sizeToFit()
            button.frame.size.width = max(80, button.frame.width + 8)
            if used > 0 && used + button.frame.width > 292, let last = rows.last, !last.isEmpty {
                rows.append([])
                used = 0
            }
            rows[rows.count - 1].append(button)
            used += button.frame.width + 6
        }
        return rows
    }

    @objc private func pressSend(_ button: NSButton) {
        let action = sendAction
        close()
        action?(button.tag)
    }
    @objc private func pressClose() { close() }
    @objc private func pickChoice(_ popUp: NSPopUpButton) { onChoose?(popUp.selectedTag()) }
    @objc private func setNotes(_ checkbox: NSButton) { Preferences.openNotes = checkbox.state == .on }
    @objc private func pressAudio() {
        close()
        onRecord?(false)
    }
    @objc private func pressScreen() {
        close()
        onRecord?(true)
    }
    @objc private func pressIgnore() {
        close()
        onIgnore?()
    }
    @objc private func pressOpen() {
        let action = openAction
        close()
        action?()
    }

    func close() {
        timer?.invalidate()
        timer = nil
        openAction = nil
        sendAction = nil
        subtitleLabel = nil
        detailLabel = nil
        choicePopUp = nil
        window?.orderOut(nil)
        window = nil
    }
}
