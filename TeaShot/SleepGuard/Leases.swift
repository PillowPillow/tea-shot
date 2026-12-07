import Foundation
import Observation

/// Short-lived claims by other apps to keep the Mac awake; each one lapses on its own unless renewed.
@Observable
final class Leases {
    static let maxCount = 32
    /// How long an id released by hand stays refused; its client would otherwise take it back at its next renewal.
    static let dismissal = Duration.seconds(15 * 60)

    /// Turning it off drops every lease; turning it back on does not restore them.
    var isListening = true {
        didSet {
            guard !isListening, !expiries.isEmpty else { return }
            expiries.removeAll()
            reschedule()
        }
    }

    private(set) var expiries: [String: Date] = [:]
    @ObservationIgnored private var dismissals: [String: Date] = [:]

    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private let now: () -> Date

    init(now: @escaping () -> Date = { .now }) {
        self.now = now
    }

    var isHolding: Bool {
        isListening && expiries.values.contains { $0 > now() }
    }

    /// Live leases grouped by app, sorted by app name.
    var holders: [LeaseHolder] {
        let current = now()
        let counts = expiries.filter { $0.value > current }.keys.reduce(into: [String: Int]()) {
            $0[Self.app(of: $1), default: 0] += 1
        }
        return counts.map { LeaseHolder(app: $0.key, count: $0.value) }.sorted { $0.app < $1.app }
    }

    /// The app part of a lease id: everything before the first dash, or the whole id when that part is empty.
    static func app(of id: String) -> String {
        guard let dash = id.firstIndex(of: "-"), dash != id.startIndex else { return id }
        return String(id[..<dash])
    }

    /// Whether a hold of `id` would be refused only because the cap is reached.
    func isFull(for id: String) -> Bool {
        expiries[id] == nil && expiries.count >= Self.maxCount && !isDismissed(id)
    }

    /// Takes or renews a lease; refuses when not listening, when the id was released by hand recently,
    /// or when a new id would exceed the cap.
    @discardableResult
    func hold(_ id: String, for ttl: Duration) -> Bool {
        guard isListening, !isDismissed(id) else { return false }
        guard expiries[id] != nil || expiries.count < Self.maxCount else { return false }
        expiries[id] = now().addingTimeInterval(ttl.timeInterval)
        reschedule()
        return true
    }

    func release(_ id: String) {
        expiries[id] = nil
        reschedule()
    }

    /// Releases a lease the human ended by hand and refuses its id for `dismissal`.
    func dismiss(_ id: String) {
        dismissals[id] = now().addingTimeInterval(Self.dismissal.timeInterval)
        release(id)
    }

    private func isDismissed(_ id: String) -> Bool {
        let current = now()
        dismissals = dismissals.filter { $0.value > current }
        return dismissals[id] != nil
    }

    func purge() {
        let current = now()
        expiries = expiries.filter { $0.value > current }
        reschedule()
    }

    private func reschedule() {
        expiryTask?.cancel()
        expiryTask = nil
        guard let next = expiries.values.min() else { return }
        let delay = max(0, next.timeIntervalSince(now()))
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.purge()
        }
    }
}

nonisolated struct LeaseHolder: Equatable {
    let app: String
    let count: Int
}
