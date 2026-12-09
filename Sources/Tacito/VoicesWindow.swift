import AppKit
import SwiftUI
import TacitoCore

@MainActor
final class VoicesWindow {
    let model: VoicesModel
    private var window: NSWindow?

    init(commands: PipelineCommands) {
        model = VoicesModel(commands: commands)
        model.close = { [weak self] in self?.window?.close() }
    }

    func show(folder: URL, title: String) {
        model.load(folder, title: title)
        if window == nil {
            let newWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            newWindow.title = L10n.text("Voices")
            newWindow.titlebarAppearsTransparent = true
            newWindow.titleVisibility = .hidden
            newWindow.appearance = NSAppearance(named: .aqua)
            newWindow.isReleasedWhenClosed = false
            let host = NSHostingController(rootView: VoicesView(model: model))
            host.sizingOptions = [.preferredContentSize]
            newWindow.contentViewController = host
            newWindow.center()
            window = newWindow
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
