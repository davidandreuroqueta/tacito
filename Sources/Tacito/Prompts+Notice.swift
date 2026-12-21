import Foundation
import TacitoCore
import TacitoSystem
import UserNotifications

extension Prompts {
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
        } else if noticePanel.finished.open {
            deferredNotice = (title, body, open)
        } else {
            noticePanel.showNotice(
                title: title, body: body, open: open.map { path in { [weak self] in self?.onOpen?(path) } })
        }
    }

    func finishedClosed() {
        finishedFolder = nil
        guard let notice = deferredNotice else { return }
        deferredNotice = nil
        notify(notice.title, notice.body, open: notice.open)
    }

    func projectFailed(_ message: String, folder: String) {
        guard finishedFolder == folder, noticePanel.finished.open else {
            notify(message, "")
            return
        }
        noticePanel.failProject(message)
    }
}
