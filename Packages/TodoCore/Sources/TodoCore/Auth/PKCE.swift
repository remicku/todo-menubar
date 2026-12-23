import CryptoKit
import Foundation

/// The secrets of one sign-in attempt: made when "Sign In…" is pressed,
/// forgotten when the attempt ends. Never stored (design.md §4.3).
///
/// - `verifier` and `challenge` are PKCE (RFC 7636). The sign-in URL carries
///   the challenge, a hash of the verifier; redeeming the code requires the
///   verifier itself. Another app that catches the redirect gets the code but
///   cannot redeem it. This is what replaces a client secret, which a native
///   app cannot keep secret.
/// - `state` is OAuth's guard against a forged redirect (RFC 6749 §10.12): a
///   code is accepted only if the redirect brings back the value the app sent.
public struct PKCE: Sendable {
    public let verifier: String
    public let state: String

    /// Fresh random values.
    public init() {
        // 32 bytes give 43 characters, the length RFC 7636 §4.1 recommends.
        verifier = Self.randomBase64URL(byteCount: 32)
        state = Self.randomBase64URL(byteCount: 16)
    }

    /// What the sign-in URL carries in place of the verifier.
    public var challenge: String { Self.challenge(for: verifier) }

    /// The S256 method: base64url of the SHA-256 of the verifier's ASCII text.
    public static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncodedString()
    }

    private static func randomBase64URL(byteCount: Int) -> String {
        // The system generator reads arc4random_buf on Apple platforms, a
        // cryptographically secure source (see `SystemRandomNumberGenerator`).
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<byteCount).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64URLEncodedString()
    }
}

// MARK: - Base64url

extension Data {
    /// Base64url without padding (RFC 4648 §5): `-` and `_` instead of `+` and
    /// `/`, no trailing `=`. The alphabet of PKCE values and of JSON Web Tokens.
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacing("+", with: "-")
            .replacing("/", with: "_")
            .replacing("=", with: "")
    }

    /// Reads base64url, with or without padding. `nil` when it is not base64url.
    init?(base64URLEncoded text: String) {
        var base64 = text.replacing("-", with: "+").replacing("_", with: "/")
        // Base64 comes in groups of four characters: put back the `=` that base64url drops.
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }
}
