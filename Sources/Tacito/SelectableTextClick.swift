import AppKit
import SwiftUI

struct SelectableTextClick: NSViewRepresentable {
    let clicked: () -> Void

    func makeNSView(context: Context) -> ClickView { ClickView(events: [.leftMouseDown, .leftMouseUp]) }

    func updateNSView(_ view: ClickView, context: Context) { view.clicked = clicked }

    final class ClickView: WindowEventView {
        var clicked: () -> Void = {}
        private var pressedAt: NSPoint?

        override func consume(_ event: NSEvent, in window: NSWindow) -> Bool {
            let released = event.type == .leftMouseUp
            if !released { pressedAt = startsClick(event, in: window) ? event.locationInWindow : nil }
            guard pressedAt != nil else { return false }
            RunLoop.main.perform(inModes: [.default]) { [weak self] in
                MainActor.assumeIsolated { self?.finish(released: released || Self.textTookTheRelease) }
            }
            return false
        }

        private func startsClick(_ event: NSEvent, in window: NSWindow) -> Bool {
            window.isKeyWindow && event.clickCount == 1 && Self.isPlain(event)
                && bounds.contains(convert(event.locationInWindow, from: nil))
                && (Self.selectableText(in: window)?.selectedRange().length ?? 0) == 0
        }

        private static var textTookTheRelease: Bool { NSApp.currentEvent?.type == .leftMouseUp }

        private func finish(released: Bool) {
            guard released, let point = pressedAt else { return }
            pressedAt = nil
            guard let window, let text = Self.selectableText(in: window), text.selectedRange().length == 0,
                text.bounds.contains(text.convert(point, from: nil))
            else { return }
            clicked()
        }
    }
}
