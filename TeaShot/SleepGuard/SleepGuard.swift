import Foundation
import Observation

@Observable
final class SleepGuard {
    nonisolated static let presets: [Duration] = [30 * 60, 3_600, 2 * 3_600, 4 * 3_600, 8 * 3_600, 12 * 3_600].map(Duration.seconds)

    /// The assertions held while active, or held by the next activation while at rest.
    private(set) var kinds = Set(PowerAssertionKind.allCases)

    /// The manual session; assertions are also held while `isHeldByLeases`.
    private(set) var isActive = false
    private(set) var isHeldByLeases = false
    private(set) var startDate: Date?
    private(set) var endDate: Date?
    /// Planned length of the current timed session, extensions included.
    private(set) var duration: Duration?
    private(set) var remaining: Duration?
    private(set) var failure: PowerAssertionError?

    @ObservationIgnored private var assertions: [PowerAssertion] = []
    /// Whether `failure` comes from a lease hold, the only failure that dropping leases clears.
    @ObservationIgnored private var leaseHoldFailed = false
    @ObservationIgnored private var countdown: Task<Void, Never>?
    @ObservationIgnored private let refreshInterval: Duration
    @ObservationIgnored private let makeAssertion: (PowerAssertionKind) throws(PowerAssertionError) -> PowerAssertion

    init(
        refreshInterval: Duration = .seconds(30),
        makeAssertion: @escaping (PowerAssertionKind) throws(PowerAssertionError) -> PowerAssertion = {
            try PowerAssertion($0, reason: "TeaShot keeps the Mac awake")
        }
    ) {
        self.refreshInterval = refreshInterval
        self.makeAssertion = makeAssertion
    }

    var isAwake: Bool { isActive || isHeldByLeases }

    /// Leases keep the Mac awake but never the screen, so the screen lock still happens while agents work.
    private static func forLeases(_ kinds: Set<PowerAssertionKind>) -> Set<PowerAssertionKind> {
        kinds.subtracting([.preventDisplaySleep])
    }

    /// 1 when awake without limit, the remaining share of a timer, 0 at rest.
    var progress: Double {
        guard isActive else { return isHeldByLeases ? 1 : 0 }
        guard let duration, let remaining, duration > .zero else { return 1 }
        return min(1, max(0, remaining / duration))
    }

    /// Takes effect at once while active; if the new assertions fail, the current ones stay held.
    func use(_ newKinds: Set<PowerAssertionKind>) {
        guard isAwake else {
            kinds = newKinds
            if !leaseHoldFailed { failure = nil }
            return
        }
        guard newKinds != kinds else {
            failure = nil
            return
        }
        if holdAssertions(isActive ? newKinds : Self.forLeases(newKinds)) {
            kinds = newKinds
        } else if !isActive {
            leaseHoldFailed = true
        }
    }

    /// Starts a new session; if the assertions cannot be held, the current session, if any, carries on unchanged.
    func activate(for duration: Duration? = nil, holding newKinds: Set<PowerAssertionKind>? = nil) {
        let newKinds = newKinds ?? kinds
        guard holdAssertions(newKinds) else { return }

        kinds = newKinds
        countdown?.cancel()
        countdown = nil
        isActive = true
        startDate = .now
        endDate = nil
        remaining = nil
        self.duration = duration
        guard let duration else { return }

        startCountdown(until: Date.now.addingTimeInterval(duration.timeInterval))
    }

    /// Holds the assertions for leases independently of the manual session; on failure, sets `failure`,
    /// and the next call with `true` tries again. Dropping leases at rest clears that failure, not a failed start.
    func holdForLeases(_ holding: Bool) {
        if holding {
            guard !isHeldByLeases else { return }
            guard isActive || holdAssertions(Self.forLeases(kinds)) else {
                leaseHoldFailed = true
                return
            }
            isHeldByLeases = true
        } else {
            // At rest nothing is held any more, so a failed lease hold no longer applies.
            if !isActive, leaseHoldFailed { failure = nil }
            guard isHeldByLeases else { return }
            isHeldByLeases = false
            if !isActive { assertions.removeAll() }
        }
    }

    func extend(by extra: Duration) {
        guard isActive, let endDate, let duration else { return }
        self.duration = duration + extra
        startCountdown(until: endDate.addingTimeInterval(extra.timeInterval))
    }

    func deactivate() {
        countdown?.cancel()
        countdown = nil
        if isHeldByLeases {
            let kept = Self.forLeases(kinds)
            assertions.removeAll { !kept.contains($0.kind) }
        } else {
            assertions.removeAll()
        }
        isActive = false
        startDate = nil
        endDate = nil
        duration = nil
        remaining = nil
        failure = nil
    }

    private func holdAssertions(_ kinds: Set<PowerAssertionKind>) -> Bool {
        leaseHoldFailed = false
        do {
            // Builds the new set before dropping the old one so the Mac is never left unguarded.
            assertions = try kinds.map { kind throws(PowerAssertionError) in try makeAssertion(kind) }
            failure = nil
            return true
        } catch {
            failure = error
            return false
        }
    }

    private func startCountdown(until end: Date) {
        countdown?.cancel()
        endDate = end
        remaining = .seconds(max(0, end.timeIntervalSinceNow))
        countdown = Task { [weak self] in await self?.runCountdown(until: end) }
    }

    private func runCountdown(until end: Date) async {
        while !Task.isCancelled {
            let left = end.timeIntervalSinceNow
            guard left > 0 else {
                deactivate()
                return
            }
            remaining = .seconds(left)
            try? await Task.sleep(for: min(refreshInterval, .seconds(left)))
        }
    }
}

extension Duration {
    nonisolated var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
