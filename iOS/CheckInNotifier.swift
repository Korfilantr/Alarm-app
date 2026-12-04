import Foundation
import UserNotifications
import UIKit

/// Check-ins are local notifications. With the phone locked and the watch on, iOS
/// mirrors them to the watch as a buzz. Tapping "I'm up" (on either device)
/// cancels that check-in's escalation alarm; ignoring it lets the alarm ring.
enum CheckInNotifier {
    static let category = "RISE_CHECKIN"
    static let ackAction = "RISE_IM_UP"

    static func registerCategories() {
        let ack = UNNotificationAction(identifier: ackAction, title: "I'm up", options: [])
        let cat = UNNotificationCategory(identifier: category, actions: [ack], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([cat])
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func schedule(times: [Date], graceSeconds: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0..<10).map { "checkin-\($0)" })
        for (i, time) in times.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = "Check-in \(i + 1) of \(times.count)"
            content.body = "Still up? Tap I'm up within \(graceSeconds) seconds or the alarm comes back."
            content.sound = .default
            content.categoryIdentifier = category
            content.interruptionLevel = .active
            content.userInfo = ["index": i]
            let interval = max(1, time.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            center.add(UNNotificationRequest(identifier: "checkin-\(i)", content: content, trigger: trigger))
        }
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: (0..<10).map { "checkin-\($0)" })
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        CheckInNotifier.registerCategories()
        PhoneConnectivity.shared.activate()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        guard content.categoryIdentifier == CheckInNotifier.category,
              let index = content.userInfo["index"] as? Int,
              response.actionIdentifier == CheckInNotifier.ackAction || response.actionIdentifier == UNNotificationDefaultActionIdentifier
        else {
            completionHandler()
            return
        }
        Task { @MainActor in
            RiseStore.shared.reload()
            AlarmService.shared.acknowledgeCheckIn(index: index)
            completionHandler()
        }
    }
}
