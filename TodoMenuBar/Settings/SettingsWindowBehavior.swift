import AppKit
import SwiftUI

/// How the settings window comes and goes in an app that lives in the menu bar
/// (PLAN.md decision 9).
///
/// The app is an *agent* (`LSUIElement`): it has no Dock icon and is not in
/// ⌘Tab. That is right for the panel, but a window of an agent app is easy to
/// lose behind other windows, and macOS does not always bring it to the front.
/// So while the settings window is open, the app becomes a regular app (Dock
/// icon, ⌘Tab, its own menu bar), and it goes back to being an agent when the
/// window closes. The *activation policy* is the AppKit setting behind that:
/// `.regular` is a normal app, `.accessory` is what `LSUIElement` gives at
/// launch.
///
/// The window is a plain `Window` scene, not the `Settings` scene: the ways to
/// open `Settings` (`SettingsLink`, `openSettings`) are reported unreliable
/// from a menu-bar-only app (PLAN.md M8).
enum SettingsWindowBehavior {
    /// The identifier of the `Window` scene, shared by the scene and `open`.
    static let windowID = "settings"

    /// Shows the settings window in front of every other app, or brings it
    /// forward if it is already open: a `Window` scene has one window at most.
    ///
    /// - Parameter openWindow: the `openWindow` action of the view that asks,
    ///   read from its environment (`@Environment(\.openWindow)`).
    static func open(with openWindow: OpenWindowAction) {
        NSApp.setActivationPolicy(.regular)
        // `activate()` (macOS 14) is the cooperative form: macOS lets the app
        // come forward because the request follows the user's own click.
        NSApp.activate()
        openWindow(id: windowID)
    }

    /// Called when the settings window has closed: back to a menu-bar-only app.
    static func didClose() {
        NSApp.setActivationPolicy(.accessory)
    }
}
