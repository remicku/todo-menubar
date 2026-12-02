import Foundation
import Testing
import TodoCore

@Suite("OAuth configuration")
struct OAuthConfigurationTests {
    static let scheme = "com.remibrenaut.todomenubar"

    @Test("A client ID is used as written", arguments: [
        "11111111-2222-3333-4444-555555555555",
        "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
    ])
    func configured(clientID: String) throws {
        let configuration = try #require(OAuthConfiguration(configuredClientID: clientID, redirectScheme: Self.scheme))
        #expect(configuration.clientID == clientID)
        #expect(configuration.redirectURI.absoluteString == "com.remibrenaut.todomenubar://auth")
    }

    @Test("Without a usable client ID the app is not configured", arguments: [
        nil,
        "",
        // The placeholder of Config/Local.example.xcconfig.
        "00000000-0000-0000-0000-000000000000",
        // What Info.plist would hold if the build setting were never expanded.
        "$(MS_CLIENT_ID)",
        // Pasted with quotes, or with a space.
        "\"11111111-2222-3333-4444-555555555555\"",
        " 11111111-2222-3333-4444-555555555555",
    ] as [String?])
    func notConfigured(clientID: String?) {
        #expect(OAuthConfiguration(configuredClientID: clientID, redirectScheme: Self.scheme) == nil)
    }
}
