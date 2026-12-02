import Foundation
import Testing
import TodoCore

@Suite("PKCE")
struct PKCETests {

    @Test("S256 gives the challenge of the example in RFC 7636, appendix B")
    func knownVector() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        #expect(PKCE.challenge(for: verifier) == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test("A new attempt has the lengths and the alphabet the RFC asks for")
    func shape() {
        let attempt = PKCE()
        #expect(attempt.verifier.count == 43)  // 32 random bytes
        #expect(attempt.state.count == 22)  // 16 random bytes
        #expect(attempt.challenge.count == 43)  // a SHA-256 hash
        #expect(attempt.challenge == PKCE.challenge(for: attempt.verifier))
        for text in [attempt.verifier, attempt.state, attempt.challenge] {
            #expect(text.allSatisfy(Self.isBase64URL), "\(text) is not base64url without padding")
        }
    }

    @Test("Two attempts share nothing")
    func fresh() {
        let first = PKCE()
        let second = PKCE()
        #expect(first.verifier != second.verifier)
        #expect(first.state != second.state)
    }

    private static func isBase64URL(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || character == "-" || character == "_")
    }
}
