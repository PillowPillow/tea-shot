import AppKit
import IOKit.pwr_mgt
import Testing

@testable import TeaShot

@Suite(.serialized)
struct AppModelTests {
    nonisolated private static let suiteName = "teashot.tests.model"
    private let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: Self.suiteName)!
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private func listeningSettings() -> AppSettings {
        let settings = AppSettings(defaults: defaults)
        settings.listensForLeases = true
        return settings
    }

    private func makeModel() -> AppModel {
        AppModel(settings: listeningSettings())
    }

    @Test func holdKeepsTheMacAwake() async throws {
        let model = makeModel()
        defer {
            model.stop()
            model.apply(.release(id: "t"))
        }

        model.apply(.hold(id: "t", ttl: .seconds(60)))

        try await waitUntil { model.sleepGuard.isAwake }
        #expect(!model.sleepGuard.isActive)
    }

    @Test func listeningOffRefusesHoldAndStart() async throws {
        let model = makeModel()
        defer {
            model.stop()
            model.apply(.release(id: "t"))
        }

        model.settings.listensForLeases = false
        // waitUntil sleeps between checks, which lets the settings observer run on the main actor.
        try await waitUntil { !model.leases.isListening }
        model.apply(.hold(id: "t", ttl: .seconds(60)))
        #expect(model.leases.holders.isEmpty)
        model.apply(.start(nil))
        await Task.yield()

        #expect(!model.sleepGuard.isAwake)
    }

    @Test func stopStillWorksWhenListeningIsOff() async throws {
        let model = makeModel()
        defer {
            model.stop()
            model.apply(.release(id: "t"))
        }

        model.start(nil)
        model.settings.listensForLeases = false
        model.apply(.stop)

        #expect(!model.sleepGuard.isActive)
    }

    @Test func listeningOffDropsHeldLeases() async throws {
        let model = makeModel()
        defer {
            model.stop()
            model.apply(.release(id: "t"))
        }

        model.apply(.hold(id: "t", ttl: .seconds(60)))
        try await waitUntil { model.sleepGuard.isAwake }

        model.settings.listensForLeases = false

        try await waitUntil { !model.sleepGuard.isAwake }
    }

    @Test func renewingAfterAFailedHoldRetries() async throws {
        final class Attempts { var count = 0 }
        let attempts = Attempts()
        let sleepGuard = SleepGuard { kind throws(PowerAssertionError) in
            attempts.count += 1
            guard attempts.count > 1 else { throw PowerAssertionError(kind: kind, code: kIOReturnError) }
            return try PowerAssertion(kind, reason: "TeaShot tests")
        }
        let model = AppModel(settings: listeningSettings(), sleepGuard: sleepGuard)
        defer {
            model.stop()
            model.apply(.release(id: "t"))
        }

        model.apply(.hold(id: "t", ttl: .seconds(60)))
        try await waitUntil { model.sleepGuard.failure != nil }
        #expect(!model.sleepGuard.isAwake)

        model.apply(.hold(id: "t", ttl: .seconds(60)))

        try await waitUntil { model.sleepGuard.isAwake }
        #expect(model.sleepGuard.failure == nil)
    }

    @Test func statusDropsHoldersWhenListeningIsOff() async throws {
        let model = makeModel()
        defer {
            model.stop()
            model.apply(.release(id: "t"))
        }

        model.apply(.hold(id: "t", ttl: .seconds(60)))
        try await waitUntil { model.sleepGuard.isAwake }
        model.settings.listensForLeases = false

        try await waitUntil { model.leases.expiries.isEmpty }
        let atRest = StatusText(isActive: false, remaining: nil, endDate: nil, startDate: nil, in: model.localization)
        #expect(model.status.title == atRest.title)
    }

    @Test func wakePurgesExpiredLeases() async throws {
        final class Clock { var now = Date.now }
        let clock = Clock()
        let wake = NotificationCenter()
        let model = AppModel(
            settings: listeningSettings(), leases: Leases(now: { clock.now }), wakeNotifications: wake)
        defer {
            model.stop()
            model.apply(.release(id: "t"))
        }

        model.apply(.hold(id: "t", ttl: .seconds(60)))
        try await waitUntil { model.sleepGuard.isAwake }
        clock.now.addTimeInterval(61)
        wake.post(name: NSWorkspace.didWakeNotification, object: nil)

        try await waitUntil { model.leases.expiries.isEmpty }
        try await waitUntil { !model.sleepGuard.isAwake }
    }

    @Test func refusedRequestsAreCountedPerApp() {
        let model = AppModel(settings: AppSettings(defaults: defaults))

        model.apply(.hold(id: "claude-a", ttl: .seconds(60)))
        model.apply(.hold(id: "claude-b", ttl: .seconds(60)))
        model.apply(.start(nil))
        model.apply(.extend)

        #expect(model.refusals == ["claude": 2, "teashot": 2])
        #expect(!model.sleepGuard.isAwake)
    }

    @Test func releaseAndStopAreNeverCountedAsRefusals() {
        let model = AppModel(settings: AppSettings(defaults: defaults))

        model.apply(.release(id: "claude-a"))
        model.apply(.stop)

        #expect(model.refusals.isEmpty)
    }

    @Test func turningListeningOnClearsRefusals() async throws {
        let model = AppModel(settings: AppSettings(defaults: defaults))
        model.apply(.hold(id: "claude-a", ttl: .seconds(60)))

        model.settings.listensForLeases = true

        try await waitUntil { model.refusals.isEmpty }
    }

    @Test func acceptedRequestIsRecordedAsTheLastOne() {
        let model = makeModel()
        defer { model.apply(.release(id: "codex-x")) }

        model.apply(.hold(id: "codex-x", ttl: .seconds(60)))

        #expect(model.lastRequest?.app == "codex")
    }

    @Test func statusNamesNoHolderWhenTheLeaseHoldFailed() async throws {
        let failing = SleepGuard { kind throws(PowerAssertionError) in
            throw PowerAssertionError(kind: kind, code: kIOReturnError)
        }
        let model = AppModel(settings: listeningSettings(), sleepGuard: failing)
        defer { model.apply(.release(id: "claude-x")) }

        model.apply(.hold(id: "claude-x", ttl: .seconds(60)))
        try await waitUntil { model.sleepGuard.failure != nil }

        let atRest = StatusText(isActive: false, remaining: nil, endDate: nil, startDate: nil, in: model.localization)
        #expect(model.status == atRest)
    }

    @Test func startWithoutMinutesUsesTheDefaultDuration() {
        let model = makeModel()
        defer { model.stop() }
        model.settings.defaultDuration = .seconds(3_600)

        model.apply(.start(nil))

        #expect(model.sleepGuard.duration == .seconds(3_600))
    }

    @Test func startWithoutMinutesNeverRunsWithoutLimit() {
        let model = makeModel()
        defer { model.stop() }
        model.settings.defaultDuration = nil

        model.apply(.start(nil))

        #expect(model.sleepGuard.duration == AppModel.unlimitedStartFallback)
    }
}
