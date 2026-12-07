import UserNotifications

/// Asks the human whether an app may keep the Mac awake.
protocol ApprovalAsking: AnyObject {
    var onAnswer: ((_ id: String, _ name: String, _ allowed: Bool) -> Void)? { get set }
    /// The human opened the question without answering it.
    var onOpen: (() -> Void)? { get set }
    func ask(app id: String, name: String, in localization: Localization)
    func withdraw(app id: String)
}

/// Asks through a notification with Allow and Don't Allow; without notification permission it shows nothing.
final class ApprovalQuestion: ApprovalAsking {
    nonisolated static let allowAction = "teashot.allow"
    nonisolated static let denyAction = "teashot.deny"
    private nonisolated static let category = "teashot.approval"
    private nonisolated static let requestPrefix = "teashot.approval."
    private nonisolated static let idKey = "id"
    private nonisolated static let nameKey = "name"

    var onAnswer: ((_ id: String, _ name: String, _ allowed: Bool) -> Void)?
    var onOpen: (() -> Void)?

    private let notifications: Notifications

    init(notifications: Notifications = .shared) {
        self.notifications = notifications
        for (action, allowed) in [(Self.allowAction, true), (Self.denyAction, false)] {
            notifications.onAction(action) { [weak self] info in
                guard let id = info[Self.idKey], let name = info[Self.nameKey] else { return }
                self?.onAnswer?(id, name, allowed)
            }
        }
        notifications.onOpen(category: Self.category) { [weak self] _ in self?.onOpen?() }
    }

    func ask(app id: String, name: String, in localization: Localization) {
        notifications.setCategory(
            UNNotificationCategory(
                identifier: Self.category,
                actions: [
                    UNNotificationAction(identifier: Self.allowAction, title: localization("Allow")),
                    UNNotificationAction(identifier: Self.denyAction, title: localization("Don't Allow"), options: .destructive),
                ],
                intentIdentifiers: []
            )
        )
        let content = UNMutableNotificationContent()
        content.title = "TeaShot"
        content.body = localization("Allow \(name) to keep your Mac awake?")
        content.categoryIdentifier = Self.category
        content.userInfo = [Self.idKey: id, Self.nameKey: name]
        notifications.post(UNNotificationRequest(identifier: Self.requestPrefix + id, content: content, trigger: nil))
    }

    func withdraw(app id: String) {
        notifications.remove(Self.requestPrefix + id)
    }
}
