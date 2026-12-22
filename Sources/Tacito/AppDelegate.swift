import AppKit
import Carbon.HIToolbox
import EventKit
import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let context = AppContext()
    private(set) lazy var observer = MeetingObserver(context: context)
    private(set) lazy var notes = NotesCoordinator(context: context)
    private(set) lazy var recording = RecordingCoordinator(
        context: context, observer: observer,
        cleanup: RecordingCleanup(notebook: context.notebook) { [unowned self] in self.notes.notesChanged($0) })
    private(set) lazy var permissions = PermissionsModel(context: context)
    private(set) lazy var searchWindow = SearchWindow(commands: context.commands)
    private(set) lazy var voices = VoicesWindow(commands: context.commands)
    private(set) lazy var people = PeopleControl(commands: context.commands, me: context.config.me) {
        [unowned self] in
        let config = self.context.config
        guard config.useCalendar else { return [] }
        return self.context.calendar.dayEvents(ignored: config.ignoredCalendars).flatMap(\.participants)
    }
    private(set) lazy var main = MainWindow(model: MainModel(people: people.model))
    private(set) lazy var workspace = Workspace(context: context, main: main.model)
    private(set) lazy var settings = SettingsController(commands: context.commands, model: main.model.settings)
    private(set) lazy var plugins = PluginsCoordinator(
        commands: context.commands, main: main.model, notebook: context.notebook, prompts: context.prompts)
    private lazy var statusItem = StatusItemPainter(context: context)
    private lazy var background = BackgroundLive(context: context)
    private lazy var agenda = AgendaWriter(context: context)
    private lazy var loop = DetectionLoop(
        context: context, observer: observer, recording: recording, background: background, agenda: agenda)
    private lazy var feedback = ProcessingFeedback(context: context) { [unowned self] in self.notes.notesChanged($0) }
    private var notesHotkey: GlobalHotkey?
    private var loginLaunch = false
    private var seenRecentVersion = 0
    private var upcomingRefreshed = Date.distantPast
    private static let shownKey = "mainWindowShown"

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let asLoginItem =
            event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
                == OSType(keyAELaunchedAsLogInItem)
        loginLaunch = asLoginItem || ProcessInfo.processInfo.systemUptime < 300
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let config = context.config
        Log.write(
            "Tacito started · \(Bundle.main.bundlePath) · meetings=\(config.expandedMeetingsDir)"
                + (loginLaunch ? " · at login" : ""))
        try? FileManager.default.createDirectory(atPath: config.expandedMeetingsDir, withIntermediateDirectories: true)
        if let problem = config.pipelineProblem() { Log.write("ERROR: " + problem.english) }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.install(menu: menu)
        connect()
        if let icon = Bundle.main.image(forResource: "AppIcon") { NSApp.applicationIconImage = icon }
        let binding = MainWindowBinding(delegate: self)
        binding.bind(main.model)
        NSApp.mainMenu = ApplicationMenu.build(target: self)
        showWindowAtLaunch()
        loop.start()
        repaint()
        context.pipeline.resumeAtLaunch()
        context.refreshRecent()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow(reason: .reopen)
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) { permissions.refresh() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        context.notebook.drop()
        context.live.cancelBackground()
        guard recording.busy else { return .terminateNow }
        let recording = recording
        Task { @MainActor in
            let outcome = await Deadline.race(seconds: Deadline.quit) { await recording.closeForTermination() }
            Log.write(Deadline.quitLine(outcome))
            Log.flush()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        context.pipeline.cancel()
        Log.flush()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        context.reloadConfig()
        StatusMenuBuilder(
            context: context, recording: recording, systemAudioProblem: permissions.systemAudioProblem?.text,
            target: self,
            menu: menu
        ).build()
    }

    func repaint() {
        MainModelUpdater(context: context, recording: recording, permissions: permissions).update(main.model)
        if context.recentVersion != seenRecentVersion {
            seenRecentVersion = context.recentVersion
            workspace.reloadOpened()
        }
        if Date().timeIntervalSince(upcomingRefreshed) >= 60 {
            upcomingRefreshed = Date()
            workspace.refreshUpcoming()
            workspace.refreshConnections()
        }
        statusItem.paint()
    }

    func showWindow(reason: WindowReason) {
        Log.write("main window: \(reason.rawValue)")
        UserDefaults.standard.set(true, forKey: AppDelegate.shownKey)
        repaint()
        if reason == .missingPermissions { main.model.openPermissions() }
        NSApp.setActivationPolicy(.regular)
        main.show()
        workspace.refreshUpcoming()
        NSApp.activate(ignoringOtherApps: true)
        permissions.refresh()
    }

    func requestScreenPermission() {
        guard !CGPreflightScreenCaptureAccess() else { return }
        Log.write("screen: asking for the screen recording permission")
        if !CGRequestScreenCaptureAccess() {
            context.prompts.notify(
                L10n.text("Screen recording permission missing"),
                L10n.text("Turn it on in Settings › Privacy › Screen Recording. Meanwhile, only audio is recorded."))
        }
        repaint()
    }

    func openVoices(_ folder: URL, title: String) {
        Log.write("voices: opening \(folder.lastPathComponent)")
        voices.show(folder: folder, title: title)
    }

    private func connect() {
        context.onChange = { [weak self] in self?.repaint() }
        permissions.onChange = { [weak self] in self?.repaint() }
        loop.onTick = { [weak self] in self?.repaint() }
        notes.currentTitle = { [weak self] in self?.recording.currentTitle ?? "" }
        background.isStillRecording = { [weak self] folder in
            guard let self else { return false }
            return self.context.recorder.folder == folder && !self.recording.stopping
        }
        connectPrompts()
        connectNotebook()
        plugins.refresh()
        connectSettings()
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: context.calendar.eventStore, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.agenda.write(force: true)
                self?.workspace.refreshUpcoming()
            }
        }
        notesHotkey = GlobalHotkey(key: kVK_ANSI_N, modifiers: cmdKey | optionKey) { [weak self] in
            self?.notes.toggle()
        }
        context.recorder.onWarning = { [weak self] warning in self?.context.lastIncident = warning }
        context.pipeline.onFinished = { [weak self] folder, result in self?.feedback.finished(folder, result) }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) {
            [weak self] _ in
            DispatchQueue.main.async { [weak self] in self?.updateDock() }
        }
    }

    private func showWindowAtLaunch() {
        let firstRun = !UserDefaults.standard.bool(forKey: AppDelegate.shownKey)
        if firstRun || !loginLaunch { showWindow(reason: firstRun ? .firstLaunch : .manualLaunch) }
        permissions.request { [weak self] in
            guard let self, !self.main.visible else { return }
            let states = self.permissions.rows().map(\.state)
            if WindowRules.showAtLaunch(firstTime: firstRun, permissions: states, sessionLaunch: self.loginLaunch) {
                self.showWindow(reason: .missingPermissions)
            }
        }
    }

    private func updateDock() {
        let hasNormalWindow = NSApp.windows.contains {
            $0.isVisible && $0.styleMask.contains(.titled) && !($0 is NSPanel)
        }
        NSApp.setActivationPolicy(hasNormalWindow ? .regular : .accessory)
    }
}
