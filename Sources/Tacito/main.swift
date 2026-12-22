import AppKit
import TacitoCore
import TacitoSystem

MainActor.assumeIsolated {
    if let directory = ProcessInfo.processInfo.environment["TACITO_CAPTURE_PANEL"], !directory.isEmpty {
        L10n.language = ProcessInfo.processInfo.environment["TACITO_CAPTURE_LANG"].flatMap { $0.isEmpty ? nil : $0 }
        PanelCapture.run(in: directory)
    }
    PrivateFiles.becomeTheDefault()
    Log.open()
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
