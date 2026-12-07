import AppKit
import TodoCore
import os

/// Opens Microsoft To Do: the panel's "Open To Do" button (PLAN.md §3.1),
/// and a task's title, which opens a search for it (decision 30, step 6.5).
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

    /// Opens the To Do app on a search for `title` (`ToDoSearchLink`): no
    /// link opens a given task there (M11). The app is launched if it is
    /// not running, and comes to the front.
    ///
    /// Without the app, nothing happens: no browser (decision 30). A blank
    /// title, which no search can find, opens the app as "Open To Do" does.
    ///
    /// - Returns: whether the To Do app is installed, so that the panel
    ///   closes only when something opens.
    static func search(for title: String) -> Bool {
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(withBundleIdentifier: appBundleIdentifier) else {
            logger.debug("To Do app not installed: no search")
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        guard let link = ToDoSearchLink.url(for: title) else {
            workspace.openApplication(at: app, configuration: configuration)
            return true
        }
        // On the main actor, like the caller; the click returns at once.
        Task {
            do {
                // To this app by name, not to whichever app claims the
                // `ms-to-do` scheme.
                _ = try await workspace.open([link], withApplicationAt: app, configuration: configuration)
            } catch {
                // The domain and code only: the link holds the title, and
                // an error's description may quote it.
                let error = error as NSError
                logger.error("Could not open the search in To Do: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            }
        }
        return true
    }

    private static let logger = Logger(subsystem: AppConfig.bundleIdentifier, category: "ToDoApp")
}
