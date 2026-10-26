import AuthenticationServices
import CryptoKit
import Foundation

/// The bits of an Apple sign-in we pass to the server.
struct AppleCredential: Sendable {
    let identityToken: String
    /// Only sent the very first time someone signs in.
    let givenName: String?
}

enum AppleSignIn {
    /// Apple gets the hash; the server gets the raw nonce and checks they match.
    static func sha256(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func credential(from auth: ASAuthorization) -> AppleCredential? {
        guard let c = auth.credential as? ASAuthorizationAppleIDCredential,
              let data = c.identityToken, let token = String(data: data, encoding: .utf8) else { return nil }
        return AppleCredential(identityToken: token, givenName: c.fullName?.givenName)
    }
}
