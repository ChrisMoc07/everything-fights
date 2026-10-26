import Foundation

/// What the server says after a Sign in with Apple.
public struct AppleLogin: Codable, Sendable, Equatable {
    public let token: String
    public let expiresAt: String
    public let playerId: String
    /// True the first time, when this sign-in claimed the name.
    public let created: Bool
}

public struct NameCheck: Codable, Sendable, Equatable {
    public let name: String
    public let available: Bool
    public let reason: String?
}

/// Player names: 3-64 letters, digits, _ or -. Same rule as the server.
public enum PlayerName {
    public static func isValid(_ s: String) -> Bool {
        (3...64).contains(s.count) && !s.hasPrefix("SYSTEM_")
            && s.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "_" || $0 == "-" }
    }

    /// Turns "Chris M." into "chris_m", so a first suggestion is always valid.
    public static func suggest(from given: String?) -> String {
        let base = (given ?? "").lowercased().unicodeScalars.map { s -> Character in
            s.isASCII && CharacterSet.alphanumerics.contains(s) ? Character(s) : "_"
        }
        var name = String(base).split(separator: "_").joined(separator: "_")
        if name.count < 3 { name = "fighter" + name }
        return String(name.prefix(24))
    }

    /// A random one-time value for Sign in with Apple. Apple gets its SHA-256, we keep the raw one.
    public static func nonce(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in chars[Int(rng.next() % UInt64(chars.count))] })
    }
}

extension APIClient {
    /// Send `playerId` only the first time (the server answers NEEDS_PLAYER_ID if it's missing).
    public func signInWithApple(identityToken: String, nonce: String?, playerId: String?) async throws -> AppleLogin {
        var body: [String: Any] = ["identityToken": identityToken]
        if let nonce { body["nonce"] = nonce }
        if let playerId { body["playerId"] = playerId }
        return try await call("POST", "/v1/auth/apple", body: body, decoding: AppleLogin.self).value
    }

    public func checkName(_ name: String) async throws -> NameCheck {
        let safe = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return try await call("GET", "/v1/names/\(safe)", decoding: NameCheck.self).value
    }
}
