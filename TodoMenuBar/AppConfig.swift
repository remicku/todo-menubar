import Foundation
import TodoCore

/// Values the app reads from its own bundle (PLAN.md §4.8).
///
/// The build writes them into `Info.plist` from `Config/App.xcconfig` and
/// `Config/Local.xcconfig`, so no Swift file repeats them.
enum AppConfig {
    /// The app's name as people see it, for strings such as "Quit %@".
    ///
    /// It is written only in `APP_DISPLAY_NAME` (`Config/App.xcconfig`,
    /// decision 22). The target's Product Name is `$(APP_DISPLAY_NAME)`, and
    /// Xcode copies the product name into `CFBundleName`. `CFBundleDisplayName`
    /// is read first because it would win in the Finder if it were ever set
    /// (PLAN.md P4). `object(forInfoDictionaryKey:)` returns the localized
    /// value when the bundle has one.
    static let displayName: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? Bundle.main.object(forInfoDictionaryKey: kCFBundleNameKey as String) as? String
        // Never reached in the built app, which always has a bundle name.
        ?? ProcessInfo.processInfo.processName

    /// `com.remibrenaut.todomenubar`, the app's permanent identity (decision 22).
    /// The keychain item's service and the sign-in redirect's scheme are this
    /// value, read from the bundle rather than written again.
    static let bundleIdentifier: String = {
        guard let identifier = Bundle.main.bundleIdentifier else {
            preconditionFailure("The app has no bundle identifier")
        }
        return identifier
    }()

    /// The locale dates and times are written in: the UI language, which
    /// macOS picked among the app's translations, with the user's region and
    /// preferences (PLAN.md §4.8). The two differ when the system language
    /// is one the app has no translation for: on a German Mac the UI falls
    /// back to English, and the dates must too ("Due yesterday", not "Due
    /// gestern").
    ///
    /// Read once, at launch, like the UI language itself.
    static let interfaceLocale: Locale =
        Bundle.main.preferredLocalizations.first.map {
            Locale(interfaceLanguage: $0, regionalSettings: .current)
        } ?? .current

    /// What the app tells Microsoft's sign-in server, or `nil` when no usable
    /// client ID is configured: the app then shows "No client ID configured"
    /// and sends nothing (step 2.4).
    ///
    /// The client ID travels `Config/Local.xcconfig` (`MS_CLIENT_ID`) →
    /// `Info.plist` (`MSClientID = $(MS_CLIENT_ID)`, PLAN.md §5B B5) → here.
    /// `OAuthConfiguration` decides what counts as usable and builds the
    /// redirect URI `<bundle identifier>://auth` (decision 23).
    static let oauth: OAuthConfiguration? = OAuthConfiguration(
        configuredClientID: Bundle.main.object(forInfoDictionaryKey: "MSClientID") as? String,
        redirectScheme: bundleIdentifier
    )
}
