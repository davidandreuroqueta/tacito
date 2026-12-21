import Foundation
import TacitoCore
import TacitoSystem
import UserNotifications

extension Prompts {
    func registerCategories() {
        guard hasBundle else { return }
        let record = NotificationAction.record.make(title: L10n.text("Record just audio"))
        let recordScreen = NotificationAction.recordScreen.make(title: L10n.text("Record with screen"))
        let ignore = NotificationAction.ignore.make(title: L10n.text("Ignore"))
        let open = NotificationAction.open.make(title: L10n.text("Open"), options: [.foreground])
        let sends = meetingActions.map {
            UNNotificationAction(identifier: $0.notificationIdentifier, title: L10n.text("Send to %@", $0.label))
        }
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(
                identifier: Prompts.questionCategory, actions: [record, recordScreen, ignore], intentIdentifiers: [],
                options: [.customDismissAction]),
            UNNotificationCategory(
                identifier: Prompts.noticeCategory, actions: [open], intentIdentifiers: [], options: []),
            UNNotificationCategory(
                identifier: Prompts.finishedCategory, actions: sends, intentIdentifiers: [], options: []),
        ])
    }

    func notifyFinished(_ title: String, _ body: String, folder: String, project: ProjectState?) {
        let actions = meetingActions
        let projectLine = project?.decision.map { _ in L10n.text("Project: %@", project?.title ?? "") }
        let fullBody = [body, projectLine].compactMap { $0 }.joined(separator: "\n")
        guard !actions.isEmpty || (project != nil && usePanel) else {
            notify(title, fullBody)
            return
        }
        let identifier = UUID().uuidString
        let inNotification = hasBundle && useNotification
        Log.write(
            "notice shown with \(actions.count) send actions (panel=\(usePanel) notification=\(inNotification))")
        if usePanel {
            finishedFolder = folder
            noticePanel.afterFinished = { [weak self] in self?.finishedClosed() }
            noticePanel.showFinished(
                title: title, body: body, sends: actions.map(\.label), project: project,
                onSend: { [weak self] index in
                    guard let self else { return }
                    if inNotification {
                        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
                    }
                    Log.write("panel: send \(folder.split(separator: "/").last ?? "") to \(actions[index].plugin)")
                    onSendMeeting?(folder, actions[index])
                },
                onProject: { [weak self] choice in self?.onProject?(folder, choice) })
        }
        guard inNotification else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = fullBody
        content.userInfo = ["folder": folder]
        content.categoryIdentifier = actions.isEmpty ? "" : Prompts.finishedCategory
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    func updateProject(_ state: ProjectState, folder: String) {
        guard finishedFolder == folder, noticePanel.finished.open else { return }
        noticePanel.updateProject(state)
    }

    func sendFromNotification(folder: String, plugin: String, hook: Int) {
        let action =
            meetingActions.first { $0.plugin == plugin && $0.hook == hook }
            ?? MeetingSendAction(plugin: plugin, hook: hook, label: plugin)
        Log.write("notification: send \(folder.split(separator: "/").last ?? "") to \(plugin)")
        noticePanel.close()
        onSendMeeting?(folder, action)
    }
}
