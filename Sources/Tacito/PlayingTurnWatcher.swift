import AppKit
import SwiftUI

struct PlayingTurnWatcher: NSViewRepresentable {
    let onScroll: (Bool) -> Void

    func makeNSView(context: Context) -> WatcherView { WatcherView() }

    func updateNSView(_ view: WatcherView, context: Context) { view.onScroll = onScroll }

    final class WatcherView: NSView {
        var onScroll: (Bool) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard let scroll = enclosingScrollView else { return }
            center.addObserver(
                self, selector: #selector(personScrolled), name: NSScrollView.didLiveScrollNotification, object: scroll)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        @objc private func personScrolled() { onScroll(bounds.intersects(visibleRect)) }
    }
}
