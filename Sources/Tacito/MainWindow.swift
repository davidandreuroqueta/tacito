import AppKit
import SwiftUI

@MainActor
final class MainWindow {
    let model: MainModel
    init(model: MainModel) { self.model = model }
    private var window: NSWindow?
    var visible: Bool { window?.isVisible ?? false }

    func show() {
        if window == nil {
            let newWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            newWindow.title = "Tácito"
            newWindow.titlebarAppearsTransparent = true
            newWindow.titleVisibility = .hidden
            newWindow.appearance = NSAppearance(named: .aqua)
            newWindow.isReleasedWhenClosed = false
            let host = NSHostingController(rootView: MainView(model: model))
            host.sizingOptions = [.preferredContentSize]
            newWindow.contentViewController = host
            newWindow.center()
            newWindow.setFrameAutosaveName("MainWindow")
            window = newWindow
        }
        window?.makeKeyAndOrderFront(nil)
    }
}
