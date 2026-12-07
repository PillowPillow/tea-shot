import Foundation
import Testing

@testable import TeaShot

struct URLSenderTests {
    private static let browsers: Set<String> = ["com.apple.Safari", "org.mozilla.firefox"]

    @Test func noLiveProcessIsTheCommandLine() {
        #expect(URLSender(bundleID: nil, name: nil, browsers: Self.browsers) == .commandLine)
    }

    @Test func aBrowserIsRecognizedByItsBundleID() {
        #expect(
            URLSender(bundleID: "com.apple.Safari", name: "Safari", browsers: Self.browsers)
                == .browser(id: "com.apple.Safari", name: "Safari"))
    }

    @Test func anyOtherBundleIsAnApp() {
        #expect(
            URLSender(bundleID: "com.apple.mail", name: "Mail", browsers: Self.browsers)
                == .app(id: "com.apple.mail", name: "Mail"))
    }

    @Test func anAppWithoutNameIsNamedByItsBundleID() {
        #expect(
            URLSender(bundleID: "com.apple.mail", name: nil, browsers: Self.browsers)
                == .app(id: "com.apple.mail", name: "com.apple.mail"))
    }

    @Test func installedBrowsersIncludeSafariInsideTheAppSandbox() {
        #expect(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil)
        #expect(URLSender.installedBrowsers().contains("com.apple.Safari"))
    }
}
