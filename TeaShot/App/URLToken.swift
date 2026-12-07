import Foundation
import Security

/// The secret that every `teashot://` URL must carry, so a web page or a link cannot send commands.
nonisolated struct URLToken: Equatable, Sendable {
    static let queryName = "token"

    let value: String

    init?(value: String) {
        guard value.wholeMatch(of: /[0-9a-f]{64}/) != nil else { return nil }
        self.value = value
    }

    /// `~/Library/Application Support/TeaShot/token` in the real home, which the entitlements and the `teashot` command name too.
    static var defaultFile: URL? {
        guard let entry = getpwuid(getuid()), let home = entry.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString: home), isDirectory: true).appending(path: "Library/Application Support/TeaShot/token")
    }

    /// Reads the token in `file`, or writes a new one when the file is missing or does not hold a valid token.
    static func loadOrCreate(at file: URL) throws -> URLToken {
        let manager = FileManager.default
        let folder = file.deletingLastPathComponent()
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        if let text = try? String(contentsOf: file, encoding: .utf8),
            let token = URLToken(value: text.trimmingCharacters(in: .whitespacesAndNewlines))
        {
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return token
        }
        let token = try random()
        guard manager.createFile(atPath: file.path, contents: Data((token.value + "\n").utf8), attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file.path]) }
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return token
    }

    func isCarried(by url: URL) -> Bool {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let given = items.filter { $0.name == Self.queryName }
        guard given.count == 1, let candidate = given[0].value else { return false }
        return Self.equalInConstantTime(Array(candidate.utf8), Array(value.utf8))
    }

    private static func random() throws -> URLToken {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return URLToken(value: bytes.map { String(format: "%02x", $0) }.joined())!
    }

    private static func equalInConstantTime(_ lhs: [UInt8], _ rhs: [UInt8]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
