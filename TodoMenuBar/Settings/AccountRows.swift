import AuthenticationServices
import SwiftUI
import TodoCore

/// The rows of the settings' Account section (PLAN.md §3.3): the address of
/// the signed-in account, how many lists it has, and Sign Out; or Sign In…
/// when signed out; and what went wrong with the last attempt.
///
/// When Microsoft no longer accepts the sign-in (the sync indicator's
/// "Sign-in required"), the account says so and offers Sign In… as well:
/// signing in again keeps the changes waiting to be sent (step 4.5), where
/// Sign Out would drop them.
struct AccountRows: View {
    /// `@Observable`: reading `state` and `problem` in `body` is enough for
    /// SwiftUI to redraw the rows when they change.
    let account: AccountStore
    /// Counts the lists once signed in, as proof that the tokens work (step 2.5).
    let check: AccessCheck?
    /// Says whether Microsoft asks for the sign-in again (`status`).
    let today: TodayStore?

    /// Opens the sign-in sheet over this view's window.
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        switch account.state {
        case .signedIn(let username):
            LabeledContent("Microsoft account") {
                VStack(alignment: .trailing, spacing: 2) {
                    // An address is data, not text to translate.
                    if let username {
                        Text(verbatim: username)
                            .textSelection(.enabled)
                    }
                    if let listCount = check?.listCount {
                        // An `Int` in the text gives the key "%lld lists", whose
                        // plural forms are in the string catalog.
                        Text("\(listCount) lists", comment: "How many lists the Microsoft To Do account has, built-in ones included.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            // Runs when the row appears: when the settings open signed in, and
            // right after a sign-in. SwiftUI cancels it if the row goes away.
            .task {
                await check?.run()
            }
            if today?.status == .signInRequired {
                LabeledContent {
                    Button("Sign In…", action: signIn)
                } label: {
                    Text("Sign-in required", comment: "Microsoft no longer accepts the app's sign-in: the person must sign in again in the settings. Shown by the sync indicator, and in the settings.")
                        .foregroundStyle(.red)
                }
            }
            Button("Sign Out") {
                Task { await account.signOut() }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

        case .signedOut, .signingIn:
            LabeledContent("Microsoft account") {
                HStack {
                    if account.state == .signingIn {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Button("Sign In…", action: signIn)
                        .disabled(account.state == .signingIn)
                }
            }
        }

        if let problem = account.problem {
            message(for: problem)
                .foregroundStyle(.red)
        }
    }

    /// Opens Microsoft's sign-in page over the settings window: the first
    /// sign-in, or the one Microsoft asks for again.
    private func signIn() {
        Task {
            await account.signIn { url, callbackScheme in
                try await webAuthenticationSession.signInRedirect(url: url, callbackScheme: callbackScheme)
            }
        }
    }

    private func message(for problem: AccountStore.Problem) -> Text {
        switch problem {
        case .offline:
            Text("Microsoft could not be reached. Check your connection.", comment: "Sign-in failed because there is no network, or Microsoft did not answer.")
        case .notPersonalAccount:
            Text("Only a personal Microsoft account can sign in.", comment: "Sign-in refused: the account is a work or school account.")
        case .signInFailed:
            Text("Sign-in failed. Try again.", comment: "Sign-in failed for any other reason.")
        case .signOutFailed:
            Text("Sign-out failed. Try again.", comment: "The app could not delete its sign-in from the keychain, so it is still signed in.")
        }
    }
}
