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
            // A `minutes` item that is present must be valid, even when it has no value.
            guard items.contains(where: { $0.name == "minutes" }) else {
                self = .start(nil)
                return
            }
            guard let minutes = value("minutes").flatMap({ Int($0) }), minutes > 0,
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
        guard let id, id.wholeMatch(of: /[a-z0-9._-]{1,64}/) != nil else { return nil }
        return id
    }
}
