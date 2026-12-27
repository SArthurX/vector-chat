import Foundation
import UserNotifications

final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error {
                AppLog.ui.error("Notification permission error: \(error.localizedDescription, privacy: .public)")
            } else {
                AppLog.ui.info("Notification permission granted: \(granted)")
            }
        }
    }

    func postIncomingMessage(from senderName: String, text: String, peerID: String) {
        let content = UNMutableNotificationContent()
        content.title = senderName
        content.body = text
        content.sound = .default
        content.userInfo = ["peerID": peerID]

        let request = UNNotificationRequest(
            identifier: "msg-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // In-app HUD banner handles foreground alerts to avoid duplicate banners.
        completionHandler([])
    }
}
