import AppKit

class WindowEventView: NSView {
    private let events: NSEvent.EventTypeMask
    private var monitor: Any?

    init(events: NSEvent.EventTypeMask) {
        self.events = events
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func consume(_ event: NSEvent, in window: NSWindow) -> Bool { false }

    static func isPlain(_ event: NSEvent) -> Bool {
        event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
    }

    static func selectableText(in window: NSWindow) -> NSTextView? {
        guard let text = window.firstResponder as? NSTextView, !text.isEditable else { return nil }
        return text
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                guard let self, let window = self.window, event.window === window else { return false }
                return self.consume(event, in: window)
            }
            return consumed ? nil : event
        }
    }
}
