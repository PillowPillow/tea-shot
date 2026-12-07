import Foundation
import Testing

@testable import TeaShot

struct LeasesTests {
    final class Clock {
        var now = Date(timeIntervalSinceReferenceDate: 0)
        func advance(_ seconds: TimeInterval) { now.addTimeInterval(seconds) }
    }

    private func makeLeases() -> (Leases, Clock) {
        let clock = Clock()
        let leases = Leases(now: { clock.now })
        return (leases, clock)
    }

    @Test func holdStartsHolding() {
        let (leases, _) = makeLeases()

        #expect(leases.hold("rex", for: .seconds(120)))
        #expect(leases.isHolding)
        #expect(leases.holders == [LeaseHolder(app: "rex", count: 1)])
    }

    @Test func holdReplacesTheExpiry() {
        let (leases, clock) = makeLeases()
        leases.hold("rex", for: .seconds(600))
        leases.hold("rex", for: .seconds(60))
        clock.advance(61)
        leases.purge()

        #expect(!leases.isHolding)
    }

    @Test func leaseExpires() {
        let (leases, clock) = makeLeases()
        leases.hold("rex", for: .seconds(120))
        clock.advance(121)
        leases.purge()

        #expect(!leases.isHolding)
        #expect(leases.holders.isEmpty)
    }

    @Test func releaseDropsTheLease() {
        let (leases, _) = makeLeases()
        leases.hold("rex", for: .seconds(120))
        leases.release("rex")

        #expect(!leases.isHolding)
    }

    @Test func notListeningRefusesHold() {
        let (leases, _) = makeLeases()
        leases.isListening = false

        #expect(!leases.hold("rex", for: .seconds(120)))
        #expect(!leases.isHolding)
    }

    @Test func turningListeningOffClearsLeases() {
        let (leases, _) = makeLeases()
        leases.hold("rex", for: .seconds(120))
        leases.isListening = false

        #expect(leases.holders.isEmpty)
    }

    @Test func relisteningDoesNotRestoreOldLeases() {
        let (leases, _) = makeLeases()
        leases.hold("rex", for: .seconds(120))
        leases.isListening = false
        leases.isListening = true

        #expect(!leases.isHolding)
        #expect(leases.holders.isEmpty)
        #expect(leases.hold("rex", for: .seconds(120)))
        #expect(leases.isHolding)
    }

    @Test func groupsByApp() {
        let (leases, _) = makeLeases()
        leases.hold("claude-a", for: .seconds(120))
        leases.hold("claude-b", for: .seconds(120))
        leases.hold("rex", for: .seconds(120))

        #expect(leases.holders == [LeaseHolder(app: "claude", count: 2), LeaseHolder(app: "rex", count: 1)])
        #expect(Leases.app(of: "rex") == "rex")
        #expect(Leases.app(of: "claude-3f2a") == "claude")
        #expect(Leases.app(of: "-x") == "-x")
    }

    @Test func capRefusesNewIdsButRenews() {
        let (leases, _) = makeLeases()
        for index in 1...Leases.maxCount {
            #expect(leases.hold("id\(index)", for: .seconds(120)))
        }

        #expect(!leases.hold("extra", for: .seconds(120)))
        #expect(leases.hold("id1", for: .seconds(120)))
    }

    @Test func expiresOnItsOwn() async throws {
        let leases = Leases()
        leases.hold("x", for: .milliseconds(200))
        #expect(leases.isHolding)

        try await waitUntil { !leases.isHolding && leases.holders.isEmpty }
    }

    @Test func dismissedIdIsRefusedUntilTheDismissalEnds() {
        let (leases, clock) = makeLeases()
        leases.hold("make-1", for: .seconds(120))

        leases.dismiss("make-1")

        #expect(!leases.isHolding)
        #expect(!leases.hold("make-1", for: .seconds(120)))
        #expect(leases.hold("make-2", for: .seconds(120)))
        clock.advance(Leases.dismissal.timeInterval + 1)
        #expect(leases.hold("make-1", for: .seconds(120)))
    }

    @Test func isFullOnlyForANewIdAtTheCap() {
        let (leases, _) = makeLeases()
        for n in 0..<Leases.maxCount { leases.hold("app-\(n)", for: .seconds(120)) }

        #expect(leases.isFull(for: "app-new"))
        #expect(!leases.isFull(for: "app-0"))
    }
}
