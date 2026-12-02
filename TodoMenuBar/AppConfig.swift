import Foundation

/// Values the app reads from its own bundle (PLAN.md §4.8).
///
/// The build writes them into `Info.plist` from `Config/App.xcconfig` and
/// `Config/Local.xcconfig`, so no Swift file repeats them. Step 2.2 adds the
/// client ID and the redirect URI here.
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
}
