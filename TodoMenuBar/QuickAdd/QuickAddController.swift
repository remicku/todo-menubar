import AppKit
import os
import SwiftUI
import TodoCore

/// Shows and hides the quick-add popup (PLAN.md §3.2, steps 5.2 and 5.3).
///
/// The global shortcut calls `toggle()` (`AppEnvironment`). The popup opens
/// centred on the screen that has the mouse, with the cursor in its field,
/// and closes on Esc, on the shortcut again, or as soon as it loses the
/// keyboard: a click in another window or app.
///
/// Return adds the task through `TodayStore.add(title:)`, as the panel's
/// field does, shows "Added" for a moment, and closes. The task is queued
/// at once and sent by the sync engine, so the popup closes the same way
/// offline: the task goes when the network returns.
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
    /// What the one `QuickAddView` shows: the field's text, its focus, and
    /// what takes its place.
    private let model: QuickAddModel
    /// Where new tasks go. `nil` without a client ID: nothing can be added.
    private let today: TodayStore?
    /// Waits for the modifiers to be released, then gives the panel the
    /// keyboard. Cancelled when the popup closes first.
    private var keyboardHandover: Task<Void, Never>?
    /// Closes the popup once "Added" has shown. Cancelled when it closes
    /// first.
    private var closeAfterAdding: Task<Void, Never>?

    /// How long "Added" shows before the popup closes (step 5.3): long
    /// enough to be seen, short enough not to wait for.
    private static let addedDuration: Duration = .milliseconds(300)

    /// - Parameters:
    ///   - today: where Return adds the task. `nil`, with `account`, when
    ///     the app has no client ID.
    ///   - account: the popup shows its field only while someone is signed
    ///     in.
    init(today: TodayStore?, account: AccountStore?) {
        self.today = today
        model = QuickAddModel(account: account)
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

    /// Opens the popup with an empty field that has the cursor, or with
    /// "Sign in from Settings" while no one is signed in.
    func show() {
        // `NSEvent.mouseLocation` is in screen coordinates, as the screens'
        // frames are. No screen at all (a Mac with its display asleep): no
        // popup.
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else {
            return
        }
        // One view for the life of the app, made at the first opening; each
        // closing empties its field. Not made in `init`: the controller is
        // built while SwiftUI builds the app's scenes, and a hosting view
        // made then stops the app ("setting value during update").
        if !(panel.contentView is NSHostingView<QuickAddView>) {
            let view = QuickAddView(model: model) { [weak self] in
                self?.submit() ?? false
            }
            let content = NSHostingView(rootView: view)
            panel.contentView = content
            panel.setContentSize(content.fittingSize)
        }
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
    /// The view stays in the panel, emptied for the next opening: emptied
    /// now, while it is off screen, so that the next opening never shows
    /// the last title or "Added" for a frame.
    func close() {
        keyboardHandover?.cancel()
        closeAfterAdding?.cancel()
        guard panel.isVisible else { return }
        // The field stops being edited first. While it is, SwiftUI leaves its
        // text alone: a title typed then dropped with Esc came back at the
        // next opening, though `title` was empty (step 5.3). The next opening
        // puts the cursor back (`takeKeyboard()`).
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        model.title = ""
        model.hasAdded = false
        Self.logger.debug("quick add closed")
    }

    /// Return in the field: adds the task to My Day, shows "Added", then
    /// closes.
    ///
    /// - Returns: `false` when there was nothing to add (a blank title), or
    ///   no field to add from: the popup then stays as it is.
    private func submit() -> Bool {
        // A second Return while "Added" shows adds nothing more.
        guard model.content == .field, let today else { return false }
        // The same call as the panel's field: it makes the title one line,
        // refuses a blank one, and queues the task for the sync engine.
        guard today.add(title: model.title) else { return false }
        model.hasAdded = true
        Self.logger.debug("quick add added a task")
        closeAfterAdding = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.addedDuration)
            } catch {
                return // Closed meanwhile: Esc, the shortcut, a click elsewhere.
            }
            self?.close()
        }
        return true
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
