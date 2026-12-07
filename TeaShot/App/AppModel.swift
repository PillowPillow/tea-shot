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
    /// Requests refused while listening is off, counted by app (at most `Leases.maxCount` apps); cleared when listening turns on.
    private(set) var refusals: [String: Int] = [:]
    private(set) var lastRequest: LeaseRequest?
    /// The last hold refused because `Leases.maxCount` leases were already live.
    private(set) var refusedAtCap: LeaseRequest?
    /// `nil` when TeaShot could not read or write its token file: every URL is then refused.
    let urlToken: URLToken?

    @ObservationIgnored private let reminder: TimerReminder

    init(
        settings: AppSettings = AppSettings(),
        sleepGuard: SleepGuard = SleepGuard(),
        leases: Leases = Leases(),
        launchAtLogin: LaunchAtLogin = LaunchAtLogin(),
        reminder: TimerReminder = TimerReminder(),
        urlToken: URLToken? = nil,
        wakeNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) {
        self.settings = settings
        self.sleepGuard = sleepGuard
        self.leases = leases
        self.launchAtLogin = launchAtLogin
        self.reminder = reminder
        self.urlToken = urlToken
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
        // Retries a lease hold that failed, so the session's end keeps the Mac awake for live leases.
        sleepGuard.holdForLeases(leases.isHolding)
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

    /// Runs a `teashot://` URL that carries the token.
    @discardableResult
    func open(_ url: URL) -> URLOutcome {
        guard let urlToken, urlToken.isCarried(by: url) else { return .refusedToken }
        guard let command = URLCommand(url: url) else { return .unknownCommand }
        apply(command)
        return .ran
    }

    /// Runs a command whose token was checked; listening gates the commands that keep the Mac awake.
    func apply(_ command: URLCommand) {
        switch command {
        case .hold(let id, let ttl):
            let app = Leases.app(of: id)
            guard accepts(from: app) else { return }
            let isNew = leases.expiries[id] == nil
            if leases.hold(id, for: ttl) {
                if isNew { refusedAtCap = nil }
            } else if leases.isFull(for: id) {
                refusedAtCap = LeaseRequest(app: app, date: .now)
            }
        case .release(let id):
            lastRequest = LeaseRequest(app: Leases.app(of: id), date: .now)
            leases.release(id)
        case .start(let duration):
            guard accepts(from: Self.commandLineApp) else { return }
            let duration = duration ?? settings.defaultDuration ?? Self.unlimitedStartFallback
            guard !keepsRunningSession(over: duration) else { return }
            start(duration)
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

    /// A start from another app never ends the running session sooner: no limit or a later end wins.
    private func keepsRunningSession(over duration: Duration) -> Bool {
        guard sleepGuard.isActive else { return false }
        guard let endDate = sleepGuard.endDate else { return true }
        return endDate >= Date.now.addingTimeInterval(duration.timeInterval)
    }

    private func accepts(from app: String) -> Bool {
        guard settings.listensForLeases else {
            if refusals[app] != nil || refusals.count < Leases.maxCount { refusals[app, default: 0] += 1 }
            return false
        }
        // `followLeaseSettings` passes the switch on to the leases only on a later turn.
        if !leases.isListening { leases.isListening = true }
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

nonisolated enum URLOutcome: Equatable, Sendable {
    case ran
    case refusedToken
    case unknownCommand
}

nonisolated struct LeaseRequest: Equatable {
    let app: String
    let date: Date
}
