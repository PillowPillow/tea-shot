import AppKit
import Observation

/// Coordinates the sleep guard with the user's settings and the end-of-timer reminder.
@Observable
final class AppModel {
    static let extensionStep = Duration.seconds(30 * 60)

    let settings: AppSettings
    let sleepGuard: SleepGuard
    let leases: Leases
    let launchAtLogin: LaunchAtLogin
    /// The preset the current timer came from, cleared once it is extended.
    private(set) var chosenPreset: Duration?
    /// Requests refused while listening is off, counted by app; cleared when listening turns on.
    private(set) var refusals: [String: Int] = [:]
    private(set) var lastRequest: LeaseRequest?

    @ObservationIgnored private let reminder: TimerReminder

    init(
        settings: AppSettings = AppSettings(),
        sleepGuard: SleepGuard = SleepGuard(),
        leases: Leases = Leases(),
        launchAtLogin: LaunchAtLogin = LaunchAtLogin(),
        reminder: TimerReminder = TimerReminder(),
        wakeNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) {
        self.settings = settings
        self.sleepGuard = sleepGuard
        self.leases = leases
        self.launchAtLogin = launchAtLogin
        self.reminder = reminder
        sleepGuard.use(settings.assertionKinds)
        leases.isListening = settings.listensForLeases
        sleepGuard.holdForLeases(leases.isHolding)
        reminder.onExtend = { [weak self] in self?.extend() }
        followSettings()
        // The expiry timer may run late across sleep; drop the leases that lapsed meanwhile.
        wakeNotifications.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.leases.purge() }
        }
    }

    var isTimed: Bool { sleepGuard.isActive && sleepGuard.endDate != nil }

    var localization: Localization { Localization(settings.language) }

    var status: StatusText {
        StatusText(
            isActive: sleepGuard.isActive,
            remaining: isTimed ? sleepGuard.remaining : nil,
            endDate: sleepGuard.endDate,
            startDate: sleepGuard.startDate,
            heldBy: sleepGuard.isHeldByLeases ? leases.holders.map(\.app) : [],
            in: localization
        )
    }

    func toggle() {
        if sleepGuard.isActive {
            stop()
        } else {
            start(settings.defaultDuration)
        }
    }

    func start(_ duration: Duration?) {
        sleepGuard.activate(for: duration, holding: settings.assertionKinds)
        guard sleepGuard.failure == nil else { return }
        chosenPreset = duration
    }

    func extend() {
        sleepGuard.extend(by: Self.extensionStep)
        chosenPreset = nil
    }

    func stop() {
        sleepGuard.deactivate()
        // The reminder observer runs on a later turn, which never comes when the app is quitting.
        reminder.cancel()
    }

    /// Runs a `teashot://` command; when listening is off, only commands that let the Mac sleep go through.
    func apply(_ command: URLCommand) {
        switch command {
        case .hold(let id, let ttl):
            guard accepts(from: Leases.app(of: id)) else { return }
            leases.hold(id, for: ttl)
        case .release(let id):
            lastRequest = LeaseRequest(app: Leases.app(of: id), date: .now)
            leases.release(id)
        case .start(let duration):
            guard accepts(from: Self.commandLineApp) else { return }
            start(duration ?? settings.defaultDuration ?? Self.unlimitedStartFallback)
        case .extend:
            guard accepts(from: Self.commandLineApp) else { return }
            extend()
        case .stop:
            stop()
        }
    }

    /// The app name given to `start` and `extend`, which carry no lease id.
    static let commandLineApp = "teashot"
    /// A start sent by another app always ends: without minutes it takes the default duration, or this one if that has no limit.
    static let unlimitedStartFallback = Duration.seconds(60 * 60)

    private func accepts(from app: String) -> Bool {
        guard settings.listensForLeases else {
            refusals[app, default: 0] += 1
            return false
        }
        lastRequest = LeaseRequest(app: app, date: .now)
        return true
    }

    private func followSettings() {
        followAssertionSettings()
        followLeaseSettings()
        followLeases()
        followReminderSettings()
    }

    private func followAssertionSettings() {
        withObservationTracking {
            _ = settings.assertionKinds
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.sleepGuard.use(self.settings.assertionKinds)
                self.followAssertionSettings()
            }
        }
    }

    private func followLeaseSettings() {
        withObservationTracking {
            _ = settings.listensForLeases
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.leases.isListening = self.settings.listensForLeases
                if self.settings.listensForLeases { self.refusals.removeAll() }
                self.followLeaseSettings()
            }
        }
    }

    /// Follows every lease change, renewals included, so a renewal retries a hold that failed.
    private func followLeases() {
        withObservationTracking {
            _ = leases.isHolding
            _ = leases.expiries
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.sleepGuard.holdForLeases(self.leases.isHolding)
                self.followLeases()
            }
        }
    }

    /// The single place that schedules the reminder: it follows the timer's end date, the reminder settings and the language.
    private func followReminderSettings() {
        withObservationTracking {
            _ = settings.reminderLead
            _ = settings.offerExtendInReminder
            _ = settings.language
            _ = sleepGuard.endDate
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.reminder.schedule(
                    end: self.sleepGuard.endDate,
                    lead: self.settings.reminderLead,
                    offerExtend: self.settings.offerExtendInReminder,
                    in: self.localization
                )
                self.followReminderSettings()
            }
        }
    }
}

nonisolated struct LeaseRequest: Equatable {
    let app: String
    let date: Date
}
