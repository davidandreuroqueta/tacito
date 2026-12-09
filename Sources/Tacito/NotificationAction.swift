import UserNotifications

enum NotificationAction: String {
    case record = "RECORD"
    case recordScreen = "RECORD_SCREEN"
    case ignore = "IGNORE"
    case open = "OPEN"

    init?(identifier: String) {
        if identifier == UNNotificationDismissActionIdentifier {
            self = .ignore
        } else {
            self.init(rawValue: identifier)
        }
    }

    func make(title: String, options: UNNotificationActionOptions = []) -> UNNotificationAction {
        UNNotificationAction(identifier: rawValue, title: title, options: options)
    }
}
