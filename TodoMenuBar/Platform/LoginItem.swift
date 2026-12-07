import Foundation
import ServiceManagement
import os

/// Opens the app at login: the settings' "Open at login" (PLAN.md §3.3,
/// step 6.4).
///
/// macOS keeps the list of apps that open at login itself (System Settings →
/// General → Login Items), and the app only asks it, through
/// ServiceManagement's `SMAppService.mainApp` (PLAN.md M10). The choice is
/// therefore never saved by the app: the toggle shows what macOS answers each
/// time, so a change made in System Settings shows too. No entitlement is
/// needed, sandbox included.
enum LoginItem {
    /// What the toggle shows.
    enum State: Equatable {
        /// macOS opens the app at each login.
        case on
        case off
        /// The app asked, but the person switched it off in System Settings
        /// (`SMAppService.Status.requiresApproval`): only there can it be
        /// switched on again.
        case blockedInSystemSettings
    }

    /// What macOS says now. The call is quick, and asks the system service
    /// that keeps the login items, so it is read again whenever the settings
    /// show, never kept.
    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled:
            .on
        case .requiresApproval:
            .blockedInSystemSettings
        // `.notFound` is what a copy that never asked can get: off as well.
        case .notRegistered, .notFound:
            .off
        @unknown default:
            .off
        }
    }

    /// Whether this copy of the app runs from /Applications, where
    /// `make install` puts it. Only that copy may switch the login item:
    /// the Debug build of `make run` has the same bundle identifier, and
    /// registering it would ask macOS to open, at each login, a copy that the
    /// next build replaces, or that `build.noindex/` no longer holds.
    static let isInApplicationsFolder: Bool = {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent()
        // `.localDomainMask` is /Applications itself; the user domain would
        // be ~/Applications, and, in the sandbox, a folder of the container.
        return FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask)
            .contains(folder)
    }()

    /// Asks macOS to open the app at each login, or no longer.
    ///
    /// A failure is only logged: the toggle reads `state` again afterwards
    /// and shows what macOS kept. While System Settings blocks the app,
    /// `register()` would fail ("launch denied by user"): the settings grey
    /// the switch then, and offer System Settings instead.
    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                // The synchronous form: for the main app nothing has to stop,
                // so it returns at once. The app keeps running.
                try SMAppService.mainApp.unregister()
            }
            logger.info("Open at login: \(enabled ? "on" : "off", privacy: .public)")
        } catch {
            logger.error("Open at login could not be switched \(enabled ? "on" : "off", privacy: .public): \(error, privacy: .public)")
        }
    }

    /// Opens System Settings on Login Items, the only place a login item the
    /// person blocked can be allowed again.
    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static let logger = Logger(subsystem: AppConfig.bundleIdentifier, category: "LoginItem")
}
