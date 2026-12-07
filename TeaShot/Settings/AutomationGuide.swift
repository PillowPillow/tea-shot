import Foundation

/// How to connect each kind of client to TeaShot: where the snippet goes, and the snippet itself.
nonisolated enum AutomationGuide: String, CaseIterable, Identifiable, Sendable {
    case claudeCode
    case codex
    case shell
    case rex
    case otherApp

    var id: Self { self }

    func title(in localization: Localization) -> String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .shell: localization("Shell")
        case .rex: "Rex"
        case .otherApp: localization("Other app")
        }
    }

    func instructions(in localization: Localization) -> String {
        switch self {
        case .claudeCode:
            localization(
                "Add these hooks to ~/.claude/settings.json. Each prompt and each tool call renews a 15-minute lease, and the end of the turn releases it. Needs jq."
            )
        case .codex:
            localization(
                "Add these hooks to ~/.codex/hooks.json. Each prompt and each tool call renews a 30-minute lease, and the end of the turn releases it. Needs jq."
            )
        case .shell:
            localization(
                "Wrap a long command: TeaShot renews the lease while it runs and releases it when it ends, even after Ctrl-C."
            )
        case .rex:
            localization(
                "Run this once. Rex then keeps the Mac awake while a pane reports that it works, agents in a sandbox included. teashot integration uninstall rex removes it."
            )
        case .otherApp:
            localization(
                "Open these URLs in the background, with the token from ~/Library/Application Support/TeaShot/token. The id names your app before its first dash. Renew the lease before its ttl runs out. An app in the App Sandbox cannot read the token."
            )
        }
    }

    var snippet: String {
        switch self {
        case .claudeCode:
            return Self.hooks(
                agent: "claude", renewOn: ["UserPromptSubmit", "PreToolUse"],
                releaseOn: ["Stop", "StopFailure", "SessionEnd"], ttl: 900, async: true)
        case .codex:
            return Self.hooks(
                agent: "codex", renewOn: ["UserPromptSubmit", "PostToolUse"], releaseOn: ["Stop", "SessionEnd"],
                ttl: 1800, async: false)
        case .shell:
            return """
                teashot run -- make release
                teashot run -- ./backup.sh --full
                """
        case .rex:
            return "teashot integration install rex"
        case .otherApp:
            return """
                token=$(cat "$HOME/Library/Application Support/TeaShot/token")
                open -g "teashot://hold?id=myapp-job42&ttl=600&token=$token"
                open -g "teashot://release?id=myapp-job42&token=$token"

                // Swift
                let tokenFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appending(path: "TeaShot/token")
                let token = try String(contentsOf: tokenFile, encoding: .utf8)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                NSWorkspace.shared.open(
                    URL(string: "teashot://hold?id=myapp-job42&ttl=600&token=\\(token)")!,
                    configuration: configuration)
                """
        }
    }

    /// The three apps refused most often, then how many others were refused.
    static func refusalSummary(_ refusals: [String: Int]) -> String {
        let sorted = refusals.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        let named = sorted.prefix(3).map { "\($0.key) (\($0.value))" }.joined(separator: ", ")
        return sorted.count > 3 ? "\(named) +\(sorted.count - 3)" : named
    }

    private static func hooks(agent: String, renewOn: [String], releaseOn: [String], ttl: Int, async: Bool) -> String {
        let session = "\(agent)-$(jq -r .session_id)"
        func entry(_ event: String, _ command: String, async: Bool) -> String {
            let flag = async ? "\"async\": true, " : ""
            let escaped = command.replacingOccurrences(of: "\"", with: "\\\"")
            return "    \"\(event)\": [\n      { \"hooks\": [{ \"type\": \"command\", \(flag)\"command\": \"\(escaped)\" }] }\n    ]"
        }
        let entries =
            renewOn.map { entry($0, "teashot hold \(session) \(ttl)", async: async) }
            + releaseOn.map { entry($0, "teashot release \(session)", async: false) }
        return "{\n  \"hooks\": {\n" + entries.joined(separator: ",\n") + "\n  }\n}"
    }
}
