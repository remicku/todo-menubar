import Foundation
import Security

/// Keeps the refresh token in the login keychain (PLAN.md §4.3, decision 1).
///
/// The item is a *generic password*, the Keychain's kind of item for a secret
/// that belongs to no website or server. Two attributes find it: its
/// *service*, the app's bundle identifier, and its *account*, `refresh-token`.
/// The Keychain Access app lists it under the bundle identifier.
///
/// It lives in the file-based login keychain, the Mac's original keychain,
/// because that one needs no entitlement. The other one, the *data protection*
/// keychain (`kSecUseDataProtectionKeychain`, access groups, iCloud sync),
/// needs the `keychain-access-groups` entitlement, which only a provisioning
/// profile can grant, and a free account's profile expires after 7 days
/// (PLAN.md A7, M2). So none of those attributes is set here, nor
/// `kSecAttrAccessible`, which macOS only honours in that other keychain.
///
/// macOS decides which apps may read the item from an access list stored with
/// it. The app that creates the item is on that list, recorded by its code
/// signature's *designated requirement* (bundle identifier and signing
/// certificate, not the exact binary), so a rebuild signed with the same
/// certificate reads it without asking. An app that is not on the list makes
/// macOS ask for the Mac's password first (PLAN.md §5C C1).
public struct KeychainTokenStore: TokenStore {
    /// The app's bundle identifier (decision 22).
    public let service: String

    /// The item's account attribute. The app keeps one item, so the account
    /// names what it holds rather than whose it is.
    static let account = "refresh-token"

    public init(service: String) {
        self.service = service
    }

    // Each method is `@concurrent`: it runs on the shared background threads,
    // never on the caller's actor. Apple's documentation warns that the SecItem
    // functions block the calling thread, and here that can last as long as a
    // password dialog stays open: the main thread must not wait with them.

    @concurrent
    public func load() async throws -> String? {
        var query = itemQuery
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            // The item holds the token's UTF-8 bytes, as `save` writes them.
            guard let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
                throw KeychainError(status: errSecDecode)
            }
            return token
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(status: status)
        }
    }

    @concurrent
    public func save(_ refreshToken: String) async throws {
        let data = Data(refreshToken.utf8)
        // Change the existing item in place: it keeps its access list, so the
        // app stays on it. Create the item the first time.
        let status = SecItemUpdate(itemQuery as CFDictionary, [kSecValueData: data] as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var item = itemQuery
            item[kSecValueData] = data
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        default:
            throw KeychainError(status: status)
        }
    }

    @concurrent
    public func delete() async throws {
        let status = SecItemDelete(itemQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }

    /// The attributes that find the item, and that a new item is created with.
    /// Not private, so that a test can read it: the tests never touch the
    /// real Keychain.
    var itemQuery: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: Self.account,
        ]
    }
}

/// A Keychain Services call failed. `status` is the result code it returned,
/// one of the `errSec…` constants of the Security framework.
public struct KeychainError: Error, Equatable, CustomStringConvertible {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }

    /// The system's own explanation of the code, for logs and debugging. It
    /// never contains the item's value.
    public var description: String {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "no description"
        return "Keychain error \(status): \(message)"
    }
}
