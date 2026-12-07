import AppKit
import os

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let urlLog = Logger(subsystem: "io.github.pillowpillow.teashot", category: "url")

    private let model = AppModel()
    private var statusItem: StatusItemController?
    private var isLaunched = false

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // NSApplication holds its delegate weakly; optimized builds may otherwise release it after the assignment.
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController(model: model)
        isLaunched = true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        // A browser that launches TeaShot may not be identifiable yet, so a launching URL does nothing.
        guard isLaunched else {
            Self.urlLog.notice("Ignored URLs that launched TeaShot")
            return
        }
        let sender = URLSender.ofCurrentEvent()
        if case .browser(let id, _) = sender {
            Self.urlLog.notice("Refused URLs from browser \(id, privacy: .public)")
        }
        for url in urls {
            guard let command = URLCommand(url: url) else {
                Self.urlLog.notice("Ignored URL: \(url.absoluteString, privacy: .public)")
                continue
            }
            model.apply(command, from: sender)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // macOS keeps pending notifications after the app quits; a reminder for a dead session would mislead.
        model.stop()
    }
}
