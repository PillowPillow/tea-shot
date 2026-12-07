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

    @Test func holdRightAfterListeningTurnsOnIsKept() async throws {
        let model = makeModel()
        defer { model.apply(.release(id: "t")) }
        model.settings.listensForLeases = false
        try await waitUntil { !model.leases.isListening }

        model.settings.listensForLeases = true
        model.apply(.hold(id: "t", ttl: .seconds(60)))

        #expect(model.leases.expiries["t"] != nil)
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

    @Test func refusalsCountAtMostMaxCountApps() {
        let model = AppModel(settings: AppSettings(defaults: defaults))
        for n in 0..<Leases.maxCount { model.apply(.hold(id: "app\(n)-x", ttl: .seconds(60))) }

        model.apply(.hold(id: "extra-x", ttl: .seconds(60)))
        model.apply(.hold(id: "app0-y", ttl: .seconds(60)))

        #expect(model.refusals.count == Leases.maxCount)
        #expect(model.refusals["extra"] == nil)
        #expect(model.refusals["app0"] == 2)
    }

    @Test func startKeepsASessionWithoutLimit() {
        let model = makeModel()
        defer { model.stop() }
        model.start(nil)

        model.apply(.start(.seconds(1_800)))

        #expect(model.sleepGuard.isActive)
        #expect(model.sleepGuard.endDate == nil)
    }

    @Test func startKeepsASessionThatEndsLater() {
        let model = makeModel()
        defer { model.stop() }
        model.start(.seconds(7_200))

        model.apply(.start(.seconds(1_800)))

        #expect(model.sleepGuard.duration == .seconds(7_200))
    }

    @Test func startReplacesASessionThatEndsSooner() {
        let model = makeModel()
        defer { model.stop() }
        model.start(.seconds(1_800))

        model.apply(.start(.seconds(7_200)))

        #expect(model.sleepGuard.duration == .seconds(7_200))
    }

    @Test func holdRefusedAtTheCapIsRecorded() {
        let model = makeModel()
        defer { for id in model.leases.expiries.keys { model.apply(.release(id: id)) } }
        for n in 0..<Leases.maxCount { model.apply(.hold(id: "app-\(n)", ttl: .seconds(60))) }
        #expect(model.refusedAtCap == nil)

        model.apply(.hold(id: "late-x", ttl: .seconds(60)))

        #expect(model.refusedAtCap?.app == "late")
    }

    private static let slackID = "com.tinyspeck.slackmacgap"
    private static let slack = URLSender.app(id: slackID, name: "Slack")
    private static let safari = URLSender.browser(id: "com.apple.Safari", name: "Safari")

    private func makeModel(approvals: ApprovalRecorder) -> AppModel {
        AppModel(settings: listeningSettings(), approvals: approvals)
    }

    @Test func browserIsRefusedEveryCommand() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        defer {
            model.stop()
            model.apply(.release(id: "web-x"))
            model.apply(.release(id: "cli-x"))
        }

        model.apply(.hold(id: "web-x", ttl: .seconds(60)), from: Self.safari)
        model.apply(.start(nil), from: Self.safari)
        #expect(model.leases.expiries.isEmpty)
        #expect(!model.sleepGuard.isActive)

        model.apply(.hold(id: "cli-x", ttl: .seconds(60)))
        model.start(.seconds(1_800))
        model.apply(.extend, from: Self.safari)
        model.apply(.release(id: "cli-x"), from: Self.safari)
        model.apply(.stop, from: Self.safari)

        #expect(model.leases.expiries["cli-x"] != nil)
        #expect(model.sleepGuard.duration == .seconds(1_800))
        #expect(model.sleepGuard.isActive)
        #expect(approvals.asked.isEmpty)
    }

    @Test func commandLineIsAcceptedWithoutQuestion() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        defer { model.apply(.release(id: "cli-x")) }

        model.apply(.hold(id: "cli-x", ttl: .seconds(60)), from: .commandLine)

        #expect(model.leases.expiries["cli-x"] != nil)
        #expect(approvals.asked.isEmpty)
    }

    @Test func allowedAppIsAccepted() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        defer {
            model.stop()
            model.apply(.release(id: "slack-x"))
        }
        model.settings.appDecisions[Self.slackID] = AppDecision(name: "Slack", isAllowed: true)

        model.apply(.hold(id: "slack-x", ttl: .seconds(60)), from: Self.slack)
        model.apply(.start(.seconds(1_800)), from: Self.slack)
        #expect(model.leases.expiries["slack-x"] != nil)
        #expect(model.sleepGuard.isActive)

        model.apply(.stop, from: Self.slack)

        #expect(!model.sleepGuard.isActive)
        #expect(approvals.asked.isEmpty)
    }

    @Test func deniedAppIsRefusedButCanRelease() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        defer {
            model.stop()
            model.apply(.release(id: "slack-x"))
        }
        model.settings.appDecisions[Self.slackID] = AppDecision(name: "Slack", isAllowed: false)

        model.apply(.hold(id: "slack-y", ttl: .seconds(60)), from: Self.slack)
        model.apply(.start(nil), from: Self.slack)
        #expect(model.leases.expiries.isEmpty)
        #expect(!model.sleepGuard.isActive)

        model.apply(.hold(id: "slack-x", ttl: .seconds(60)))
        model.start(.seconds(1_800))
        model.apply(.extend, from: Self.slack)
        model.apply(.stop, from: Self.slack)
        #expect(model.sleepGuard.duration == .seconds(1_800))
        #expect(model.sleepGuard.isActive)

        model.apply(.release(id: "slack-x"), from: Self.slack)

        #expect(model.leases.expiries.isEmpty)
        #expect(approvals.asked.isEmpty)
    }

    @Test func unknownAppIsRefusedAndAskedOnce() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        defer { model.stop() }

        model.apply(.hold(id: "slack-x", ttl: .seconds(60)), from: Self.slack)
        model.apply(.hold(id: "slack-x", ttl: .seconds(60)), from: Self.slack)
        model.apply(.start(nil), from: Self.slack)

        #expect(model.leases.expiries.isEmpty)
        #expect(!model.sleepGuard.isActive)
        #expect(approvals.asked == [Self.slackID])
        #expect(model.pendingApprovals == [Self.slackID: "Slack"])
    }

    @Test func unknownAppCanReleaseWithoutQuestion() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        defer { model.apply(.release(id: "slack-x")) }
        model.apply(.hold(id: "slack-x", ttl: .seconds(60)))

        model.apply(.release(id: "slack-x"), from: Self.slack)

        #expect(model.leases.expiries.isEmpty)
        #expect(approvals.asked.isEmpty)
    }

    @Test func unknownAppIsRefusedStopWithoutQuestion() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        defer { model.stop() }
        model.start(nil)

        model.apply(.stop, from: Self.slack)

        #expect(model.sleepGuard.isActive)
        #expect(approvals.asked.isEmpty)
    }

    @Test func listeningOffAsksNoQuestion() {
        let approvals = ApprovalRecorder()
        let model = AppModel(settings: AppSettings(defaults: defaults), approvals: approvals)

        model.apply(.hold(id: "slack-x", ttl: .seconds(60)), from: Self.slack)

        #expect(model.leases.expiries.isEmpty)
        #expect(approvals.asked.isEmpty)
        #expect(model.pendingApprovals.isEmpty)
        #expect(model.refusals == ["slack": 1])
    }

    @Test func answerAllowsTheApp() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        defer { model.apply(.release(id: "slack-x")) }
        model.apply(.hold(id: "slack-x", ttl: .seconds(60)), from: Self.slack)

        approvals.onAnswer?(Self.slackID, "Slack", true)
        model.apply(.hold(id: "slack-x", ttl: .seconds(60)), from: Self.slack)

        #expect(model.settings.appDecisions[Self.slackID] == AppDecision(name: "Slack", isAllowed: true))
        #expect(model.pendingApprovals.isEmpty)
        #expect(model.leases.expiries["slack-x"] != nil)
    }

    @Test func decidingWithdrawsTheQuestion() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        model.apply(.hold(id: "slack-x", ttl: .seconds(60)), from: Self.slack)

        model.decide(app: Self.slackID, name: "Slack", allowed: false)

        #expect(model.settings.appDecisions[Self.slackID] == AppDecision(name: "Slack", isAllowed: false))
        #expect(model.pendingApprovals.isEmpty)
        #expect(approvals.withdrawn == [Self.slackID])
    }

    @Test func openingTheQuestionShowsTheAutomationSettings() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        var opened = 0
        model.onShowAutomation = { opened += 1 }

        approvals.onOpen?()

        #expect(opened == 1)
    }

    @Test func forgettingAnAppAsksAgain() {
        let approvals = ApprovalRecorder()
        let model = makeModel(approvals: approvals)
        model.decide(app: Self.slackID, name: "Slack", allowed: true)

        model.forget(app: Self.slackID)
        model.apply(.hold(id: "slack-x", ttl: .seconds(60)), from: Self.slack)

        #expect(model.settings.appDecisions.isEmpty)
        #expect(model.leases.expiries.isEmpty)
        #expect(approvals.asked == [Self.slackID])
    }
}

private final class ApprovalRecorder: ApprovalAsking {
    var onAnswer: ((_ id: String, _ name: String, _ allowed: Bool) -> Void)?
    var onOpen: (() -> Void)?
    private(set) var asked: [String] = []
    private(set) var withdrawn: [String] = []

    func ask(app id: String, name: String, in localization: Localization) {
        asked.append(id)
    }

    func withdraw(app id: String) {
        withdrawn.append(id)
    }
}
