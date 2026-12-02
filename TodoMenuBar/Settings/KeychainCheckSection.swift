#if DEBUG
import SwiftUI
import TodoCore

/// A section of the settings window for the hand check of step 2.2
/// (PLAN.md §6 and §5C C1), compiled into Debug builds only.
///
/// It writes a test value into the keychain item that will hold the refresh
/// token, reads it back and deletes it, through the same `KeychainTokenStore`
/// the app will use. It also shows what `AppConfig` read from the bundle.
///
/// Its text is not translated: it is a tool for the developer that Release
/// builds leave out, so `Text(verbatim:)` keeps it out of the string catalog.
/// It never shows what the item holds, only whether it is the test value, so
/// that a real refresh token can never appear on screen. Step 2.4, where
/// signing in uses the item for real, removes this section.
struct KeychainCheckSection: View {
    /// The item of the refresh token: service = bundle identifier, account =
    /// `refresh-token`.
    private let store = KeychainTokenStore(service: AppConfig.bundleIdentifier)
    @State private var itemState = "not read yet"

    /// Short, and nothing like a token, so no scan would ever mistake it for one.
    private static let testValue = "keychain-check"

    var body: some View {
        Section {
            LabeledContent {
                // Never the value itself, as `make check-signing` does.
                Text(verbatim: AppConfig.oauth == nil ? "not configured" : "set")
            } label: {
                Text(verbatim: "Client ID")
            }
            LabeledContent {
                Text(verbatim: AppConfig.oauth?.redirectURI.absoluteString ?? "none")
            } label: {
                Text(verbatim: "Redirect URI")
            }
            LabeledContent {
                Text(verbatim: itemState)
            } label: {
                Text(verbatim: "Keychain item")
            }
            HStack {
                // `Task` runs each call without blocking the button; the store
                // does the keychain work off the main thread (`@concurrent`).
                Button { Task { await save() } } label: { Text(verbatim: "Save Test Value") }
                Button { Task { await read() } } label: { Text(verbatim: "Read") }
                Button { Task { await delete() } } label: { Text(verbatim: "Delete") }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } header: {
            Text(verbatim: "Keychain check (Debug builds only)")
        }
    }

    private func save() async {
        do {
            try await store.save(Self.testValue)
            await read()
        } catch {
            itemState = "\(error)"
        }
    }

    private func read() async {
        do {
            switch try await store.load() {
            case nil: itemState = "empty"
            case Self.testValue: itemState = "holds the test value"
            case .some: itemState = "holds another value (not shown)"
            }
        } catch {
            itemState = "\(error)"
        }
    }

    private func delete() async {
        do {
            try await store.delete()
            await read()
        } catch {
            itemState = "\(error)"
        }
    }
}
#endif
