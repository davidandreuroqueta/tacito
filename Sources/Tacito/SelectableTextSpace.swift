import AppKit
import SwiftUI

struct SelectableTextSpace: NSViewRepresentable {
    let pressed: () -> Void

    func makeNSView(context: Context) -> SpaceView { SpaceView(events: .keyDown) }

    func updateNSView(_ view: SpaceView, context: Context) { view.pressed = pressed }

    final class SpaceView: WindowEventView {
        var pressed: () -> Void = {}

        override func consume(_ event: NSEvent, in window: NSWindow) -> Bool {
            guard event.charactersIgnoringModifiers == " ", Self.isPlain(event),
                Self.selectableText(in: window) != nil
            else { return false }
            if !event.isARepeat { pressed() }
            return true
        }
    }
}
