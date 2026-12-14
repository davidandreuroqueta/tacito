import AppKit
import SwiftUI

@MainActor
final class MainWindow: NSObject, NSWindowDelegate {
    let model: MainModel
    init(model: MainModel) { self.model = model }
    private var window: NSWindow?
    private static let frameName = "WorkspaceWindow"
    var visible: Bool { window?.isVisible ?? false }

    func show() {
        if window == nil {
            let newWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            newWindow.title = "Tácito"
            newWindow.titlebarAppearsTransparent = true
            newWindow.titleVisibility = .hidden
            newWindow.appearance = NSAppearance(named: .aqua)
            newWindow.isReleasedWhenClosed = false
            newWindow.collectionBehavior.insert(.fullScreenPrimary)
            newWindow.minSize = NSSize(width: 980, height: 620)
            newWindow.backgroundColor = .white
            newWindow.contentViewController = NSHostingController(rootView: MainView(model: model))
            newWindow.delegate = self
            if !newWindow.setFrameUsingName(Self.frameName), let screen = NSScreen.main {
                newWindow.setFrame(screen.visibleFrame, display: false)
            }
            newWindow.setFrameAutosaveName(Self.frameName)
            window = newWindow
        }
        guard let window else { return }
        window.makeKeyAndOrderFront(nil)
        if Preferences.mainFullScreen, !transitioning, !window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
    }

    func windowWillClose(_ notification: Notification) { model.leaveMeeting() }
    func windowWillEnterFullScreen(_ notification: Notification) { transitioning = true }
    func windowWillExitFullScreen(_ notification: Notification) { transitioning = true }
    func windowDidEnterFullScreen(_ notification: Notification) {
        transitioning = false
        Preferences.mainFullScreen = true
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        transitioning = false
        guard window?.isVisible == true, !closing else { return }
        Preferences.mainFullScreen = false
    }

    private var closing = false
    private var transitioning = false
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        closing = true
        DispatchQueue.main.async { [weak self] in self?.closing = false }
        return true
    }
}
