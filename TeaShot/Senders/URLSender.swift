import AppKit

/// Who sent a `teashot://` URL, as far as macOS lets TeaShot tell.
nonisolated enum URLSender: Equatable, Sendable {
    /// No live app: the CLI through `open`, `osascript`, a script. The listening switch is its consent.
    case commandLine
    case browser(id: String, name: String)
    case app(id: String, name: String)

    init(bundleID: String?, name: String?, browsers: Set<String>) {
        guard let bundleID else {
            self = .commandLine
            return
        }
        let name = name ?? bundleID
        self = browsers.contains(bundleID) ? .browser(id: bundleID, name: name) : .app(id: bundleID, name: name)
    }

    /// The sender of the Apple event being handled; valid only during `application(_:open:)`.
    @MainActor static func ofCurrentEvent() -> URLSender {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
            let pid = event.attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value,
            let app = NSRunningApplication(processIdentifier: pid)
        else { return .commandLine }
        return URLSender(bundleID: app.bundleIdentifier, name: app.localizedName, browsers: installedBrowsers())
    }

    /// Every app that can open web pages, so a new browser needs no list update.
    static func installedBrowsers() -> Set<String> {
        let web = URL(string: "https://example.com")!
        return Set(NSWorkspace.shared.urlsForApplications(toOpen: web).compactMap { Bundle(url: $0)?.bundleIdentifier })
    }
}
