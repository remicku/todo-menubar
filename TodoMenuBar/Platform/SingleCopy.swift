import AppKit
import TodoCore
import os

/// Keeps one copy of the app running (PLAN.md step 6.4).
///
/// macOS runs every copy of the app that is opened, even with the same bundle
/// identifier: the one in /Applications, the Debug build, a build of Xcode
/// found by Spotlight. Each would add its icon to the menu bar, and all would
/// share the token, the cache and the outbox (`RunningCopy` says why that
/// matters). The copy that started first stays; a later one quits at once.
/// `make run` and `make install` quit the running copy before they open the
/// new one, so they are not concerned.
enum SingleCopy {
    /// Ends this process if another copy of the app started before it.
    ///
    /// Called before anything else runs (`AppEnvironment.init`): no token
    /// read, no request sent, no shortcut registered, so there is nothing to
    /// save or to stop, and `exit` is enough. Nothing shows: the icon of the
    /// copy that stays is already in the menu bar, and macOS offers no way to
    /// open its panel from here (PLAN.md M6).
    static func quitIfAnotherIsRunning() {
        let me = NSRunningApplication.current
        // macOS lists the running apps by bundle identifier, this one
        // included; a copy that is quitting no longer counts.
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: AppConfig.bundleIdentifier)
            .filter { !$0.isTerminated }
            .map { RunningCopy(processID: $0.processIdentifier, launchDate: $0.launchDate) }
        let current = RunningCopy(processID: me.processIdentifier, launchDate: me.launchDate)
        guard current.mustQuit(seeing: running) else { return }
        logger.notice("Another copy of the app is already running: this one quits")
        exit(0)
    }

    private static let logger = Logger(subsystem: AppConfig.bundleIdentifier, category: "SingleCopy")
}
