import AppKit
import Foundation
import TacitoCore
import TacitoSystem
import UserNotifications

@MainActor
final class Prompts: NSObject, UNUserNotificationCenterDelegate {
    static let questionCategory = "RECORD_QUESTION"
    static let noticeCategory = "NOTICE"
    static let finishedCategory = "RECORDING_FINISHED"
    static let questionID = "question"

    var onRecord: ((Bool, String) -> Void)?
    var onIgnore: (() -> Void)?
    var onOpen: ((String) -> Void)?
    var onChoose: ((Int) -> Void)?
    var onSendMeeting: ((String, MeetingSendAction) -> Void)?
    var onProject: ((String, ProjectChoice) -> Void)?
    var finishedFolder: String?
    var meetingActions: [MeetingSendAction] = [] {
        didSet { if meetingActions != oldValue { registerCategories() } }
    }
    var mode = PromptMode.auto

    private let questionPanel = PromptPanel()
    let noticePanel = PromptPanel(below: true)
    private(set) var allowed = false
    static var inApp: Bool { Bundle.main.bundlePath.hasSuffix(".app") }
    var hasBundle: Bool { Prompts.inApp }

    func prepare() {
        questionPanel.onRecord = { [weak self] screen in
            self?.removeQuestion()
            self?.onRecord?(screen, "panel")
        }
        questionPanel.onChoose = { [weak self] index in self?.onChoose?(index) }
        questionPanel.onIgnore = { [weak self] in
            self?.removeQuestion()
            self?.onIgnore?()
        }
        guard hasBundle else {
            Log.write("notices: no bundle (swift run): panel only")
            return
        }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerCategories()
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, failure in
            Log.write("notifications: \(granted ? "allowed" : "NOT allowed") \(failure.map { "\($0)" } ?? "")")
            DispatchQueue.main.async { [weak self] in self?.refreshSettings() }
        }
    }

    func refreshSettings(_ ready: (@MainActor @Sendable (PermissionState, Bool) -> Void)? = nil) {
        guard hasBundle else {
            ready?(.denied, false)
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let authorization = settings.authorizationStatus
            let isAlert = settings.alertStyle == .alert
            DispatchQueue.main.async { [weak self] in
                self?.allowed = authorization == .authorized
                ready?(PermissionState(notifications: authorization), isAlert)
            }
        }
    }

    var useNotification: Bool {
        switch mode {
        case .notification, .both, .auto: return allowed
        case .panel: return false
        }
    }
    var usePanel: Bool {
        switch mode {
        case .panel, .both, .auto: return true
        case .notification: return !allowed
        }
    }

    private var questionApp = ""

    private func line(_ title: String?) -> String {
        [questionApp, title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    func ask(app: String, title: String?, detail: String, choices: [String] = []) {
        refreshSettings()
        questionApp = app
        let header = L10n.text("Record this meeting?")
        let line = line(title)
        if usePanel {
            questionPanel.showQuestion(title: header, subtitle: line, detail: detail, choices: choices)
        }
        if useNotification {
            let content = UNMutableNotificationContent()
            content.title = header
            content.subtitle = line
            content.body = detail
            content.categoryIdentifier = Prompts.questionCategory
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: Prompts.questionID, content: content, trigger: nil))
        }
        Log.write("question: \(app) (panel=\(usePanel) notification=\(useNotification))")
    }

    func updateQuestion(title: String?, detail: String) {
        questionPanel.updateQuestion(subtitle: line(title), detail: detail)
    }

    func selectQuestionChoice(_ index: Int) { questionPanel.selectChoice(index) }

    func removeQuestion(reason: String? = nil) {
        if let reason { Log.write("question withdrawn: \(reason)") }
        questionPanel.close()
        guard hasBundle else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Prompts.questionID])
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Prompts.questionID])
    }

    func notify(_ title: String, _ body: String, open: String? = nil) {
        Log.write("notice shown" + (open == nil ? "" : " with a link"))
        if hasBundle && allowed {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            if let open {
                content.userInfo = ["open": open]
                content.categoryIdentifier = Prompts.noticeCategory
            }
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        } else {
            noticePanel.showNotice(
                title: title, body: body, open: open.map { path in { [weak self] in self?.onOpen?(path) } })
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let request = response.notification.request.identifier
        let path = response.notification.request.content.userInfo["open"] as? String
        let folder = response.notification.request.content.userInfo["folder"] as? String
        DispatchQueue.main.async {
            if let folder, let send = MeetingSendAction.fromNotification(action) {
                self.sendFromNotification(folder: folder, plugin: send.plugin, hook: send.hook)
            } else {
                self.answer(action: action, request: request, path: path)
            }
        }
        completionHandler()
    }

    private func answer(action: String, request: String, path: String?) {
        switch NotificationAction(identifier: action) {
        case .record?:
            questionPanel.close()
            onRecord?(false, "notification")
        case .recordScreen?:
            questionPanel.close()
            onRecord?(true, "notification")
        case .ignore?:
            guard request == Prompts.questionID else { return }
            questionPanel.close()
            onIgnore?()
        case .open?, nil:
            if let path { onOpen?(path) }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

extension PermissionState {
    init(notifications status: UNAuthorizationStatus) {
        switch status {
        case .authorized, .provisional, .ephemeral: self = .allowed
        case .notDetermined: self = .undecided
        default: self = .denied
        }
    }
}
