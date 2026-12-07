import Foundation
import Testing

@testable import TeaShot

struct AutomationGuideTests {
    private func events(_ guide: AutomationGuide) throws -> [String: [[String: Any]]] {
        let data = Data(guide.snippet.utf8)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(root["hooks"] as? [String: [[String: Any]]])
    }

    private func commands(_ entries: [[String: Any]]?) -> [String] {
        (entries ?? []).flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.compactMap { $0["command"] as? String }
    }

    @Test func claudeCodeHooksAreValidJSON() throws {
        let hooks = try events(.claudeCode)

        #expect(Set(hooks.keys) == ["UserPromptSubmit", "PreToolUse", "Stop", "StopFailure", "SessionEnd"])
        #expect(commands(hooks["PreToolUse"]) == ["teashot hold claude-$(jq -r .session_id) 900"])
        #expect(commands(hooks["Stop"]) == ["teashot release claude-$(jq -r .session_id)"])
    }

    @Test func claudeCodeHoldHooksFinishBeforeTheStopRelease() throws {
        let hooks = try events(.claudeCode).values.flatMap { $0 }.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }

        #expect(hooks.allSatisfy { $0["async"] == nil })
    }

    @Test func codexHooksAreValidJSON() throws {
        let hooks = try events(.codex)

        #expect(Set(hooks.keys) == ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd"])
        #expect(commands(hooks["PostToolUse"]) == ["teashot hold codex-$(jq -r .session_id) 1800"])
    }

    @Test func shellSnippetCallsTeashotFromThePath() {
        #expect(AutomationGuide.shell.snippet.hasPrefix("teashot run -- "))
    }

    @Test func rexSnippetInstallsTheBridge() {
        #expect(AutomationGuide.rex.snippet == "teashot integration install rex")
    }

    @Test func otherAppSnippetSendsTheTokenWithEveryURL() {
        let urls = AutomationGuide.otherApp.snippet.split(separator: "teashot://").dropFirst()

        #expect(urls.count == 3)
        #expect(urls.allSatisfy { $0.prefix(while: { $0 != "\"" }).contains("&token=") })
    }

    @Test func refusalSummaryNamesEveryAppUpToThree() {
        #expect(AutomationGuide.refusalSummary(["claude": 3, "teashot": 1]) == "claude (3), teashot (1)")
    }

    @Test func refusalSummaryKeepsTheThreeBusiestAppsAndCountsTheRest() {
        let refusals = ["a": 1, "b": 5, "c": 2, "d": 9, "e": 1]

        #expect(AutomationGuide.refusalSummary(refusals) == "d (9), b (5), c (2) +2")
    }
}
