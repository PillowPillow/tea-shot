import AppKit
import os

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let urlLog = Logger(subsystem: "io.github.pillowpillow.teashot", category: "url")

    private let model = AppModel(urlToken: AppDelegate.loadToken())
    private var statusItem: StatusItemController?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // NSApplication holds its delegate weakly; optimized builds may otherwise release it after the assignment.
        withExtendedLifetime(delegate) { app.run() }
    }

    private static func loadToken() -> URLToken? {
        guard let file = URLToken.defaultFile else {
            urlLog.error("No home folder for the token file")
            return nil
        }
        do {
            return try URLToken.loadOrCreate(at: file)
        } catch {
            urlLog.error("Token file failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController(model: model)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            // The query carries the token, so only the command name is logged.
            let command = url.host() ?? ""
            switch model.open(url) {
            case .ran: Self.urlLog.debug("Ran \(command, privacy: .public)")
            case .refusedToken: Self.urlLog.notice("Refused \(command, privacy: .public): wrong or missing token")
            case .unknownCommand: Self.urlLog.notice("Ignored an invalid \(command, privacy: .public) URL")
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // macOS keeps pending notifications after the app quits; a reminder for a dead session would mislead.
        model.stop()
    }
}
