import Foundation

/// A validated `teashot://` command sent by another app.
nonisolated enum URLCommand: Equatable, Sendable {
    case hold(id: String, ttl: Duration)
    case release(id: String)
    case start(Duration?)
    case extend
    case stop

    private static let ttlRange = 10...43_200

    init?(url: URL) {
        guard url.scheme?.lowercased() == "teashot",
            let host = url.host(),
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        let items = components.queryItems ?? []

        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value
        }

        switch host.lowercased() {
        case "hold":
            guard let id = Self.validID(value("id")),
                let ttl = value("ttl").flatMap({ Int($0) }),
                Self.ttlRange.contains(ttl)
            else { return nil }
            self = .hold(id: id, ttl: .seconds(ttl))
        case "release":
            guard let id = Self.validID(value("id")) else { return nil }
            self = .release(id: id)
        case "start":
            guard let item = items.first(where: { $0.name == "minutes" }) else {
                self = .start(nil)
                return
            }
            guard let minutes = item.value.flatMap({ Int($0) }), minutes > 0,
                minutes <= Int.max / 60,
                SleepGuard.presets.contains(.seconds(minutes * 60))
            else { return nil }
            self = .start(.seconds(minutes * 60))
        case "extend": self = .extend
        case "stop": self = .stop
        default: return nil
        }
    }

    private static func validID(_ id: String?) -> String? {
        guard let id, (1...64).contains(id.utf8.count),
            id.utf8.allSatisfy({ ($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x2E || $0 == 0x5F || $0 == 0x2D })
        else { return nil }
        return id
    }
}
