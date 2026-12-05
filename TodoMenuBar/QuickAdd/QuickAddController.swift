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
///
/// The popup shows at once, but takes the keyboard only once the shortcut's
/// modifier keys are released. Taken while ⌃ and ⌥ are still down, the
/// keyboard would carry their release away from the app in front, which
/// then believes them still held: Ghostty stayed in its ⌃⌥ selection mode
/// after the popup closed (step 5.2).
final class QuickAddController: NSObject, NSWindowDelegate {
    private let panel = QuickAddPanel()
    /// The field's text and its focus, shared with the one `QuickAddView`.
    private let model = QuickAddModel()
    /// Waits for the modifiers to be released, then gives the panel the
    /// keyboard. Cancelled when the popup closes first.
    private var keyboardHandover: Task<Void, Never>?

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
        // One view for the life of the app, made at the first opening; each
        // opening empties its field. Not made in `init`: the controller is
        // built while SwiftUI builds the app's scenes, and a hosting view
        // made then stops the app ("setting value during update").
        if !(panel.contentView is NSHostingView<QuickAddView>) {
            let content = NSHostingView(rootView: QuickAddView(model: model))
            panel.contentView = content
            panel.setContentSize(content.fittingSize)
        }
        model.title = ""
        let size = panel.frame.size
        // `visibleFrame` leaves out the menu bar and the Dock. Whole points,
        // so that the text is not drawn between pixels.
        let area = screen.visibleFrame
        let origin = NSPoint(
            x: (area.midX - size.width / 2).rounded(),
            y: (area.midY - size.height / 2).rounded()
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        // On screen now, above the other windows of its level, even though
        // the app is not active; the keyboard stays where it was for the
        // moment.
        panel.orderFrontRegardless()
        // A clear window's shadow is computed from what it has drawn.
        panel.invalidateShadow()
        Self.logger.debug("quick add shown")

        keyboardHandover?.cancel()
        keyboardHandover = Task { [weak self] in
            do {
                try await Self.modifiersReleased()
            } catch {
                return // The popup closed meanwhile.
            }
            await self?.takeKeyboard()
        }
    }

    /// Closes the popup; the app that was in front gets the keyboard back.
    /// The view stays in the panel: the next opening empties its field.
    func close() {
        keyboardHandover?.cancel()
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        Self.logger.debug("quick add closed")
    }

    /// Makes the panel the key window, then puts the cursor in the field:
    /// what is typed goes there. The app stays inactive
    /// (`.nonactivatingPanel`).
    private func takeKeyboard() async {
        guard panel.isVisible else { return }
        panel.makeKey()
        model.focusRequests += 1
        // The view applies the request at its next update.
        await Task.yield()
        // The field's text is edited by the window's shared "field editor",
        // an `NSTextView`: when it is the first responder, typing goes to
        // the field.
        let fieldHasFocus = (panel.firstResponder as? NSTextView)?.isFieldEditor == true
        Self.logger.debug("quick add has the keyboard: \(self.panel.isKeyWindow), field focused: \(fieldHasFocus)")
    }

    /// Returns once ⌃, ⌥, ⌘ and ⇧ are all released, or after a second if
    /// they stay down. `NSEvent.modifierFlags` reads the keyboard itself,
    /// whichever app has it, and needs no permission; watching the keys'
    /// events in another app would need one. Throws when cancelled.
    private static func modifiersReleased() async throws {
        let modifiers: NSEvent.ModifierFlags = [.control, .option, .command, .shift]
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        while !NSEvent.modifierFlags.isDisjoint(with: modifiers), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try Task.checkCancellation()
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
