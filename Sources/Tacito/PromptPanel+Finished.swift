import AppKit
import TacitoCore

struct FinishedParts {
    var open = false
    var state: ProjectState?
    var confirmed: ProjectState?
    var popUp: NSPopUpButton?
    var status: NSTextField?
    var onProject: ((ProjectChoice) -> Void)?
}

extension PromptPanel {
    static let projectRowHeight: CGFloat = 52

    func showFinished(
        title: String, body: String, sends: [String], project: ProjectState?,
        onSend: @escaping (Int) -> Void, onProject: @escaping (ProjectChoice) -> Void
    ) {
        let rows = finishedRows(sends)
        let projectHeight = project == nil ? 0 : Self.projectRowHeight
        let (panel, content) = base(height: 66 + projectHeight + CGFloat(rows.count) * 32)
        let height = content.frame.height
        let iconView = icon("waveform", color: .controlAccentColor)
        iconView.frame = NSRect(x: 16, y: height - 44, width: 28, height: 28)
        let titleLabel = label(title, size: 13, weight: .semibold)
        titleLabel.frame = NSRect(x: 54, y: height - 32, width: 290, height: 18)
        let bodyLabel = label(body, size: 11.5, weight: .regular, color: .secondaryLabelColor)
        bodyLabel.frame = NSRect(x: 54, y: height - 50, width: 290, height: 16)
        for view in [iconView, titleLabel, bodyLabel] { content.addSubview(view) }
        sendAction = onSend
        finished.open = true
        if let project { addProjectRow(project, top: height - 58, in: content, onProject: onProject) }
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

    func updateProject(_ state: ProjectState) {
        finished.confirmed = state
        show(state, status: state.status ?? "", failed: false)
    }

    func failProject(_ message: String) {
        guard let confirmed = finished.confirmed else { return }
        show(confirmed, status: message, failed: true)
    }

    private func show(_ state: ProjectState, status: String, failed: Bool) {
        finished.state = state
        guard let popUp = finished.popUp else { return }
        fill(popUp, state)
        finished.status?.stringValue = status
        finished.status?.textColor = failed ? .systemRed : .tertiaryLabelColor
    }

    private func addProjectRow(
        _ state: ProjectState, top: CGFloat, in content: NSView, onProject: @escaping (ProjectChoice) -> Void
    ) {
        let caption = label(L10n.text("Project"), size: 11.5, weight: .medium, color: .secondaryLabelColor)
        caption.frame = NSRect(x: 54, y: top - 20, width: 60, height: 16)
        let popUp = NSPopUpButton(frame: NSRect(x: 112, y: top - 24, width: 236, height: 24), pullsDown: false)
        popUp.controlSize = .small
        popUp.font = .systemFont(ofSize: 11.5)
        popUp.autoenablesItems = false
        popUp.target = self
        popUp.action = #selector(pickProject(_:))
        let status = label(state.status ?? "", size: 10.5, weight: .regular, color: .tertiaryLabelColor)
        status.frame = NSRect(x: 54, y: top - 42, width: 292, height: 14)
        finished = FinishedParts(
            open: true, state: state, confirmed: state, popUp: popUp, status: status, onProject: onProject)
        fill(popUp, state)
        for view in [caption, popUp, status] { content.addSubview(view) }
    }

    private func fill(_ popUp: NSPopUpButton, _ state: ProjectState) {
        popUp.removeAllItems()
        let menu = popUp.menu ?? NSMenu()
        if state.decision == nil {
            let placeholder = NSMenuItem(title: state.title, action: nil, keyEquivalent: "")
            placeholder.isEnabled = false
            placeholder.tag = -1
            menu.addItem(placeholder)
        }
        for (index, choice) in state.choices.enumerated() {
            if choice == .none { menu.addItem(.separator()) }
            let item = NSMenuItem(title: ProjectState.label(choice), action: nil, keyEquivalent: "")
            item.tag = index
            menu.addItem(item)
            if state.isSelected(choice) { popUp.select(item) }
        }
        if state.decision == nil { popUp.selectItem(withTag: -1) }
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

    @objc private func pickProject(_ popUp: NSPopUpButton) {
        guard let state = finished.state, let index = popUp.selectedItem?.tag, state.choices.indices.contains(index)
        else { return }
        let choice = state.choices[index]
        show(choice == .new ? state : state.choosing(choice), status: "", failed: false)
        finished.onProject?(choice)
    }

    @objc private func pressSend(_ button: NSButton) {
        let action = sendAction
        let after = afterFinished
        close()
        action?(button.tag)
        after?()
    }

    @objc private func pressClose() {
        let after = afterFinished
        close()
        after?()
    }
}
