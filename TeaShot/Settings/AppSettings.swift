import Foundation
import Observation

@Observable
final class AppSettings {
    var keepDisplayAwake: Bool { didSet { defaults.set(keepDisplayAwake, forKey: Key.keepDisplayAwake) } }
    var keepDiskAwake: Bool { didSet { defaults.set(keepDiskAwake, forKey: Key.keepDiskAwake) } }
    var preventSystemSleep: Bool { didSet { defaults.set(preventSystemSleep, forKey: Key.preventSystemSleep) } }
    var showRemainingTime: Bool { didSet { defaults.set(showRemainingTime, forKey: Key.showRemainingTime) } }
    var offerExtendInReminder: Bool { didSet { defaults.set(offerExtendInReminder, forKey: Key.offerExtendInReminder) } }
    /// Whether other apps may keep the Mac awake through `teashot://` URLs.
    var listensForLeases: Bool { didSet { defaults.set(listensForLeases, forKey: Key.listensForLeases) } }
    var language: AppLanguage { didSet { defaults.set(language.rawValue, forKey: Key.language) } }
    /// What ⌘E starts; `nil` means no limit.
    var defaultDuration: Duration? { didSet { defaults.set(Self.seconds(defaultDuration), forKey: Key.defaultDuration) } }
    /// How long before the end the reminder fires; `.zero` disables it.
    var reminderLead: Duration { didSet { defaults.set(Self.seconds(reminderLead), forKey: Key.reminderLead) } }
    /// The human's answer for each app that sent a `teashot://` URL, by bundle id.
    var appDecisions: [String: AppDecision] {
        didSet { defaults.set(appDecisions.mapValues(\.plist), forKey: Key.appDecisions) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.keepDisplayAwake: true,
            Key.keepDiskAwake: true,
            Key.preventSystemSleep: true,
            Key.showRemainingTime: true,
            Key.offerExtendInReminder: true,
            Key.listensForLeases: false,
            Key.defaultDuration: 0,
            Key.reminderLead: 300,
            Key.language: AppLanguage.system.rawValue,
        ])
        keepDisplayAwake = defaults.bool(forKey: Key.keepDisplayAwake)
        keepDiskAwake = defaults.bool(forKey: Key.keepDiskAwake)
        preventSystemSleep = defaults.bool(forKey: Key.preventSystemSleep)
        showRemainingTime = defaults.bool(forKey: Key.showRemainingTime)
        offerExtendInReminder = defaults.bool(forKey: Key.offerExtendInReminder)
        listensForLeases = defaults.bool(forKey: Key.listensForLeases)
        let duration = defaults.integer(forKey: Key.defaultDuration)
        defaultDuration = duration > 0 ? .seconds(duration) : nil
        reminderLead = .seconds(defaults.integer(forKey: Key.reminderLead))
        language = defaults.string(forKey: Key.language).flatMap(AppLanguage.init(rawValue:)) ?? .system
        let decisions = defaults.dictionary(forKey: Key.appDecisions) as? [String: [String: Any]] ?? [:]
        appDecisions = decisions.compactMapValues(AppDecision.init(plist:))
    }

    var assertionKinds: Set<PowerAssertionKind> {
        var kinds: Set<PowerAssertionKind> = [.preventIdleSystemSleep]
        if keepDisplayAwake { kinds.insert(.preventDisplaySleep) }
        if keepDiskAwake { kinds.insert(.preventDiskIdle) }
        if preventSystemSleep { kinds.insert(.preventSystemSleep) }
        return kinds
    }

    private static func seconds(_ duration: Duration?) -> Int {
        Int(duration?.components.seconds ?? 0)
    }

    private enum Key {
        static let keepDisplayAwake = "keepDisplayAwake"
        static let keepDiskAwake = "keepDiskAwake"
        static let preventSystemSleep = "preventSystemSleep"
        static let showRemainingTime = "showRemainingTime"
        static let offerExtendInReminder = "offerExtendInReminder"
        static let listensForLeases = "listensForLeases"
        static let defaultDuration = "defaultDurationSeconds"
        static let reminderLead = "reminderLeadSeconds"
        static let language = "language"
        static let appDecisions = "appDecisions"
    }
}

nonisolated struct AppDecision: Equatable, Sendable {
    let name: String
    let isAllowed: Bool

    init(name: String, isAllowed: Bool) {
        self.name = name
        self.isAllowed = isAllowed
    }

    fileprivate init?(plist: [String: Any]) {
        guard let name = plist["name"] as? String, let isAllowed = plist["allowed"] as? Bool else { return nil }
        self.init(name: name, isAllowed: isAllowed)
    }

    fileprivate var plist: [String: Any] { ["name": name, "allowed": isAllowed] }
}
