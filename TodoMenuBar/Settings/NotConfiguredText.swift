import SwiftUI

/// What the panel and the settings say when the app was built without a
/// usable client ID (design.md §3.1, §4.3): `MS_CLIENT_ID` is missing from
/// `Config/Local.xcconfig`, or still the placeholder. The app then sends no
/// request at all.
struct NotConfiguredText: View {
    var body: some View {
        Text("No client ID configured. See the README.", comment: "Shown when the app was built without a Microsoft client ID. README is the name of a file: keep it as is.")
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
    }
}
