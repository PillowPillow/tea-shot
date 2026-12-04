import Foundation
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

    private func makeModel() -> AppModel {
        AppModel(settings: AppSettings(defaults: defaults))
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
        let model = AppModel(settings: AppSettings(defaults: defaults), sleepGuard: sleepGuard)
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
}
