import AppKit
import SwiftUI
import TacitoCore
import TacitoSystem
import UniformTypeIdentifiers

extension AppDelegate {
    @objc func application(_ application: NSApplication, open urls: [URL]) { importMeetings(urls) }

    @objc func chooseMeetingsToImport() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.message = L10n.text("Choose the meetings you shared from the phone (.tacito files).")
        panel.prompt = L10n.text("Import")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: PhoneMeeting.fileExtension)].compactMap { $0 }
        guard panel.runModal() == .OK else { return }
        importMeetings(panel.urls)
    }

    func importMeetings(_ files: [URL]) {
        Log.write("import: \(files.count) files")
        context.imports.add(files)
    }

    func connectImports() {
        let imports = context.imports
        imports.onProgress = { [weak self] progress in
            guard let self else { return }
            if self.main.model.importNotice?.kind != .working { self.showWindow(reason: .phoneImport) }
            self.main.model.importNotice = progress
        }
        imports.onImported = { [weak self] meeting in
            self?.context.pipeline.enqueue(URL(fileURLWithPath: meeting.folder))
        }
        imports.onFinished = { [weak self] report in self?.importFinished(report) }
        DispatchQueue.main.async { imports.start() }
    }

    private func importFinished(_ report: PhoneImportReport) {
        let model = main.model
        if !main.visible { showWindow(reason: .phoneImport) }
        if let meeting = report.meetingToOpen {
            workspace.open(meeting.folder)
        } else if report.severalMeetings {
            model.section = .meetings
            model.opened = nil
        }
        model.importNotice = report.notice
        if let notice = report.notice { AccessibilityNotification.Announcement(notice.text).post() }
        context.refreshRecent()
    }
}
