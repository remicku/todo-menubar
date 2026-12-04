import AppKit

/// Opens Microsoft To Do from the panel's "Open To Do" button (PLAN.md §3.1).
///
/// The Mac app when it is installed, otherwise My Day on the web. Step 6.5
/// adds the search for a task's title (decision 30).
enum ToDoAppLauncher {
    /// The To Do Mac app (PLAN.md M11).
    static let appBundleIdentifier = "com.microsoft.to-do-mac"

    /// My Day in To Do on the web, for a Mac without the app.
    static let webMyDay = URL(string: "https://to-do.live.com/tasks/myday")

    /// Opens the To Do app, or the web page in the default browser.
    ///
    /// Launch Services finds the app by its bundle identifier wherever it is
    /// installed. Opening another app or a web page is allowed from the
    /// sandbox: Launch Services does it, not the app.
    static func open() {
        let workspace = NSWorkspace.shared
        if let app = workspace.urlForApplication(withBundleIdentifier: appBundleIdentifier) {
            // Brings the app forward if it is already running.
            workspace.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        } else if let webMyDay {
            workspace.open(webMyDay)
        }
    }
}
