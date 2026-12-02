import AuthenticationServices
import SwiftUI
import TodoCore

/// The rows of the settings' Account section (PLAN.md §3.3): the address of
/// the signed-in account and Sign Out, or Sign In… when signed out, and what
/// went wrong with the last attempt.
struct AccountRows: View {
    /// `@Observable`: reading `state` and `problem` in `body` is enough for
    /// SwiftUI to redraw the rows when they change.
    let account: AccountStore

    /// Opens the sign-in sheet over this view's window.
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        switch account.state {
        case .signedIn(let username):
            LabeledContent("Microsoft account") {
                // An address is data, not text to translate.
                if let username {
                    Text(verbatim: username)
                        .textSelection(.enabled)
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
                    Button("Sign In…") {
                        Task {
                            await account.signIn { url, callbackScheme in
                                try await webAuthenticationSession.signInRedirect(url: url, callbackScheme: callbackScheme)
                            }
                        }
                    }
                    .disabled(account.state == .signingIn)
                }
            }
        }

        if let problem = account.problem {
            message(for: problem)
                .foregroundStyle(.red)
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
