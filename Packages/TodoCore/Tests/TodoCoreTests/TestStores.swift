import Foundation
import TodoCore

struct StoreFailure: Error {}

/// A `TokenStore` that records what it is asked to save, and can fail like a
/// Keychain that cannot be read or written.
actor TestTokenStore: TokenStore {
    /// Which of its operations throw `StoreFailure`.
    struct Failures: OptionSet, Sendable {
        let rawValue: Int
        static let load = Failures(rawValue: 1 << 0)
        static let save = Failures(rawValue: 1 << 1)
        static let delete = Failures(rawValue: 1 << 2)
    }

    private var refreshToken: String?
    private let failures: Failures
    /// Every refresh token saved, in order.
    private(set) var saved: [String] = []

    init(refreshToken: String? = "fake-refresh-token-1", failing failures: Failures = []) {
        self.refreshToken = refreshToken
        self.failures = failures
    }

    /// The token held, read directly: unlike `load()`, it never fails.
    var current: String? {
        refreshToken
    }

    func load() throws -> String? {
        if failures.contains(.load) { throw StoreFailure() }
        return refreshToken
    }

    func save(_ refreshToken: String) throws {
        if failures.contains(.save) { throw StoreFailure() }
        saved.append(refreshToken)
        self.refreshToken = refreshToken
    }

    func delete() throws {
        if failures.contains(.delete) { throw StoreFailure() }
        refreshToken = nil
    }
}

/// A `UserDefaults` suite of its own, deleted when the test lets go of it, so
/// that no test reads or leaves values in the real preferences.
final class TemporaryDefaults {
    let name = "TodoCoreTests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        guard let defaults = UserDefaults(suiteName: name) else {
            preconditionFailure("No UserDefaults suite named \(name)")
        }
        self.defaults = defaults
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
    }
}

/// A folder of its own in the temporary directory, deleted with everything in
/// it when the test lets go of it. `url` itself does not exist until
/// something creates it, as the app's Application Support folder at first launch.
final class TemporaryDirectory {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "TodoCoreTests.\(UUID().uuidString)", directoryHint: .isDirectory)

    /// What the folder holds, file names only; empty when it does not exist.
    var fileNames: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false)).sorted()) ?? []
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}
