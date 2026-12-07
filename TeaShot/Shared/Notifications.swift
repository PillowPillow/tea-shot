import AppKit
import UserNotifications

/// The app's one notification center delegate, shared by the features that post notifications.
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifications()

    let center = UNUserNotificationCenter.current()

    private var categories: [String: UNNotificationCategory] = [:]
    private var handlers: [String: () -> Void] = [:]

    override init() {
        super.init()
        center.delegate = self
        // Clears notifications left by a crash, unless another copy sharing the bundle ID (or the test host) still owns them.
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count <= 1 {
            center.removeAllPendingNotificationRequests()
            center.removeAllDeliveredNotifications()
        }
    }

    /// `setNotificationCategories` replaces every category, so each feature's one is kept here.
    func setCategory(_ category: UNNotificationCategory) {
        categories[category.identifier] = category
        center.setNotificationCategories(Set(categories.values))
    }

    func onAction(_ action: String, perform handler: @escaping () -> Void) {
        handlers[action] = handler
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        await MainActor.run { handlers[action]?() }
    }
}
