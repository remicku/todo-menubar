import Foundation
import Security
import Testing
// `@testable` reaches `KeychainTokenStore.itemQuery`, which is internal.
@testable import TodoCore

/// The stores are used through the protocol, as `AccessTokenProvider` will
/// use them (step 2.3).
@Suite("Token store")
struct TokenStoreTests {
    @Test("An empty store has no refresh token")
    func empty() async throws {
        let store: any TokenStore = InMemoryTokenStore()
        #expect(try await store.load() == nil)
    }

    @Test("A saved refresh token replaces the previous one")
    func saveReplaces() async throws {
        let store: any TokenStore = InMemoryTokenStore(refreshToken: "first")
        #expect(try await store.load() == "first")
        try await store.save("second")
        #expect(try await store.load() == "second")
    }

    @Test("Deleting forgets the refresh token, and deleting again is not an error")
    func delete() async throws {
        let store: any TokenStore = InMemoryTokenStore(refreshToken: "token")
        try await store.delete()
        #expect(try await store.load() == nil)
        try await store.delete()
        #expect(try await store.load() == nil)
    }
}

/// The Keychain itself is checked by hand (PLAN.md §7, step 2.2): a test that
/// used it would write into the login keychain of whoever runs `make test`.
/// What can be checked here is which item the store asks for.
@Suite("Keychain item")
struct KeychainItemTests {
    @Test("The item is a generic password named by the bundle identifier and `refresh-token`, and nothing else")
    func itemQuery() {
        let query = KeychainTokenStore(service: "com.remibrenaut.todomenubar").itemQuery

        #expect(query[kSecClass] as? String == kSecClassGenericPassword as String)
        #expect(query[kSecAttrService] as? String == "com.remibrenaut.todomenubar")
        #expect(query[kSecAttrAccount] as? String == "refresh-token")
        // Nothing more: no data protection keychain, access group, iCloud sync
        // or accessibility class. Each would need an entitlement that only a
        // provisioning profile grants, or works only with one (PLAN.md A7, M2).
        #expect(query.count == 3)
        #expect(query[kSecUseDataProtectionKeychain] == nil)
        #expect(query[kSecAttrAccessGroup] == nil)
        #expect(query[kSecAttrSynchronizable] == nil)
        #expect(query[kSecAttrAccessible] == nil)
    }
}
