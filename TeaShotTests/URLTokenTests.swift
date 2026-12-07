import Foundation
import Testing

@testable import TeaShot

struct URLTokenTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "teashot-token-\(UUID().uuidString)")
    private var file: URL { folder.appending(path: "token") }
    private static let token = URLToken(value: String(repeating: "0f", count: 32))!

    private func permissions(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    private func write(_ text: String, mode: Int = 0o644) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
    }

    @Test func createsAPrivateTokenFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }

        let token = try URLToken.loadOrCreate(at: file)

        #expect(token.value.count == 64)
        #expect(try String(contentsOf: file, encoding: .utf8) == token.value + "\n")
        #expect(try permissions(file) == 0o600)
        #expect(try permissions(folder) == 0o700)
    }

    @Test func reusesTheTokenInTheFileAndTightensItsMode() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(Self.token.value + "\n")

        let token = try URLToken.loadOrCreate(at: file)

        #expect(token == Self.token)
        #expect(try permissions(file) == 0o600)
    }

    @Test(arguments: ["", "not a token\n", String(repeating: "AB", count: 32)])
    func replacesAFileWithoutAValidToken(content: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(content)

        let token = try URLToken.loadOrCreate(at: file)

        #expect(try String(contentsOf: file, encoding: .utf8) == token.value + "\n")
        #expect(try permissions(file) == 0o600)
    }

    @Test func eachNewTokenIsDifferent() throws {
        let other = folder.appending(path: "other")
        defer { try? FileManager.default.removeItem(at: folder) }

        let first = try URLToken.loadOrCreate(at: file)
        let second = try URLToken.loadOrCreate(at: other)

        #expect(first != second)
    }

    @Test func rejectsAValueThatIsNot64LowercaseHexDigits() {
        #expect(URLToken(value: String(repeating: "0", count: 63)) == nil)
        #expect(URLToken(value: String(repeating: "g", count: 64)) == nil)
        #expect(URLToken(value: String(repeating: "0", count: 64)) != nil)
    }

    @Test func isCarriedOnlyByAURLWithExactlyThisToken() {
        let value = Self.token.value

        #expect(Self.token.isCarried(by: URL(string: "teashot://stop?token=\(value)")!))
        #expect(Self.token.isCarried(by: URL(string: "teashot://hold?id=a&ttl=60&token=\(value)")!))
        #expect(!Self.token.isCarried(by: URL(string: "teashot://stop")!))
        #expect(!Self.token.isCarried(by: URL(string: "teashot://stop?token=")!))
        #expect(!Self.token.isCarried(by: URL(string: "teashot://stop?token=\(value.dropLast())")!))
        #expect(!Self.token.isCarried(by: URL(string: "teashot://stop?token=\(value)0")!))
        #expect(!Self.token.isCarried(by: URL(string: "teashot://stop?token=\(String(repeating: "f0", count: 32))")!))
        #expect(!Self.token.isCarried(by: URL(string: "teashot://stop?token=\(value)&token=\(value)")!))
    }
}
