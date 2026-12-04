import Foundation
import Testing

@testable import TeaShot

struct URLCommandTests {
    nonisolated private static let validCases: [(String, URLCommand)] = [
        ("teashot://hold?id=rex&ttl=120", .hold(id: "rex", ttl: .seconds(120))),
        ("teashot://hold?id=claude-3f2a-9b&ttl=43200", .hold(id: "claude-3f2a-9b", ttl: .seconds(43_200))),
        ("teashot://release?id=rex", .release(id: "rex")),
        ("teashot://start", .start(nil)),
        ("teashot://start?minutes=60", .start(.seconds(3_600))),
        ("teashot://extend", .extend),
        ("teashot://stop", .stop),
        ("teashot://hold?id=rex&ttl=120&label=x", .hold(id: "rex", ttl: .seconds(120))),
        (
            "teashot://hold?id=\(String(repeating: "a", count: 64))&ttl=10",
            .hold(id: String(repeating: "a", count: 64), ttl: .seconds(10))
        ),
    ]

    nonisolated private static let invalidCases: [String] = [
        "teashot://hold?ttl=120",
        "teashot://hold?id=Rex&ttl=120",
        "teashot://hold?id=a%20b&ttl=120",
        "teashot://hold?id=\(String(repeating: "a", count: 65))&ttl=120",
        "teashot://hold?id=rex",
        "teashot://hold?id=rex&ttl=abc",
        "teashot://hold?id=rex&ttl=9",
        "teashot://hold?id=rex&ttl=43201",
        "teashot://hold?id=rex&ttl=1e3",
        "teashot://start?minutes=7",
        "teashot://start?minutes",
        "teashot://start?minutes=",
        "teashot://release",
        "teashot://release?id=",
        "teashot://release?id=r%C3%A9x",
        "teashot://release?id=rex%0A",
        "teashot://explode",
        "http://hold?id=rex&ttl=120",
    ]

    @Test(arguments: validCases)
    func parsesEveryCommand(string: String, expected: URLCommand) throws {
        let url = try #require(URL(string: string))
        #expect(URLCommand(url: url) == expected)
    }

    @Test(arguments: invalidCases)
    func rejectsInvalidURLs(string: String) throws {
        let url = try #require(URL(string: string))
        #expect(URLCommand(url: url) == nil)
    }
}
