import AppKit
import OSLog
import UserNotifications

/// The app's one notification center delegate, shared by the features that post notifications.
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifications()

    let center = UNUserNotificationCenter.current()

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "TeaShot", category: "Notifications")
    private var categories: [String: UNNotificationCategory] = [:]
    private var handlers: [String: ([String: String]) -> Void] = [:]
    private var openHandlers: [String: ([String: String]) -> Void] = [:]
    private var generations: [String: Int] = [:]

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

    func onAction(_ action: String, perform handler: @escaping ([String: String]) -> Void) {
        handlers[action] = handler
    }

    /// Runs when the human clicks the body of a notification in `category`.
    func onOpen(category: String, perform handler: @escaping ([String: String]) -> Void) {
        openHandlers[category] = handler
    }

    func post(_ request: UNNotificationRequest) {
        let identifier = request.identifier
        let generation = generations[identifier, default: 0]
        Task {
            do {
                // A `remove` during the authorization prompt must win over this late add.
                guard try await center.requestAuthorization(options: [.alert, .sound]),
                    generations[identifier, default: 0] == generation
                else { return }
                try await center.add(request)
            } catch {
                logger.error("Notification failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func remove(_ identifier: String) {
        generations[identifier, default: 0] += 1
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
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
        let category = response.notification.request.content.categoryIdentifier
        var info: [String: String] = [:]
        for case (let key as String, let value as String) in response.notification.request.content.userInfo {
            info[key] = value
        }
        await MainActor.run {
            if action == UNNotificationDefaultActionIdentifier {
                openHandlers[category]?(info)
            } else {
                handlers[action]?(info)
            }
        }
    }
}
