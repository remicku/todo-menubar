import AppKit
import os
import SwiftUI

/// Shows and hides the quick-add popup (PLAN.md §3.2, step 5.2).
///
/// The global shortcut calls `toggle()` (`AppEnvironment`). The popup opens
/// centred on the screen that has the mouse, with the cursor in its field,
/// and closes on Esc, on the shortcut again, or as soon as it loses the
/// keyboard: a click in another window or app.
///
/// The app is never activated: the panel is non-activating
/// (`QuickAddPanel`), so the app you were in stays in front and gets the
/// keyboard back when the popup closes.
final class QuickAddController: NSObject, NSWindowDelegate {
    private let panel = QuickAddPanel()

    override init() {
        super.init()
        // The delegate is told when the panel loses the keyboard.
        panel.delegate = self
        panel.onCancel = { [weak self] in
            self?.close()
        }
    }

    /// Opens the popup, or closes it if it is open.
    func toggle() {
        if panel.isVisible {
            close()
        } else {
            show()
        }
    }

    /// Opens the popup with an empty field that has the cursor.
    func show() {
        // `NSEvent.mouseLocation` is in screen coordinates, as the screens'
        // frames are. No screen at all (a Mac with its display asleep): no
        // popup.
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else {
            return
        }
        // A new SwiftUI view each time: the field starts empty, and the
        // view's `onAppear` gives it the cursor.
        let content = NSHostingView(rootView: QuickAddView())
        panel.contentView = content
        let size = content.fittingSize
        // `visibleFrame` leaves out the menu bar and the Dock. Whole points,
        // so that the text is not drawn between pixels.
        let area = screen.visibleFrame
        let origin = NSPoint(
            x: (area.midX - size.width / 2).rounded(),
            y: (area.midY - size.height / 2).rounded()
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        // Key: the keyboard goes to the panel. Front: above the other
        // windows of its level. The app stays inactive (`.nonactivatingPanel`).
        panel.makeKeyAndOrderFront(nil)
        // A clear window's shadow is computed from what it has drawn.
        panel.invalidateShadow()
        Self.logger.debug("quick add shown")
    }

    /// Closes the popup; the app that was in front gets the keyboard back.
    /// The view stays in the panel until the next `show()` replaces it.
    func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        Self.logger.debug("quick add closed")
    }

    // MARK: NSWindowDelegate

    /// A click in another window or app takes the keyboard: the popup
    /// closes, as Spotlight does. Also called when `close()` hides it, which
    /// then finds it hidden already.
    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    /// The subsystem is the bundle identifier (decision 22), as in `TodoCore`.
    private static let logger = Logger(subsystem: AppConfig.bundleIdentifier, category: "QuickAdd")
}
