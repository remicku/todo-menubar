import AppKit

/// The floating window of the quick-add popup (PLAN.md §3.2, decision 10).
///
/// A *panel* (`NSPanel`) is a window made to float over other windows, like an
/// inspector. Three settings make this one behave like Spotlight:
///
/// - `.nonactivatingPanel`: it takes the keyboard without making the app
///   active. The app you were in stays the active one (its name stays in the
///   menu bar), and gets the keyboard back when the panel closes.
/// - `.borderless`: no title bar and no frame; the SwiftUI content draws its
///   own rounded shape on a clear window. A borderless window refuses the
///   keyboard unless it says otherwise, hence `canBecomeKey`.
/// - level `.floating` and the collection behaviour: above ordinary windows,
///   on every Space, and over full-screen apps.
///
/// The panel only knows how it looks and when Esc is pressed:
/// `QuickAddController` decides when it shows and when it closes.
final class QuickAddPanel: NSPanel {
    /// Called when Esc is pressed in the panel.
    var onCancel: () -> Void = {}

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        level = .floating
        // On every Space (`canJoinAllSpaces`), and next to an app in full
        // screen (`fullScreenAuxiliary`). `canJoinAllApplications` (macOS 13)
        // lets it join the Space of another app shown full screen; the SDK
        // recommends it for floating windows and overlays.
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary]
        // A panel hides by default when its app stops being the active one.
        // This app is usually not active at all, and the controller closes
        // the panel itself when it loses the keyboard.
        hidesOnDeactivate = false
        // The controller keeps this one panel for the life of the app.
        isReleasedWhenClosed = false
        // Clear, so that only the content's rounded shape shows; the shadow
        // follows that shape.
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
    }

    /// Never decoded from a file: the panel is only made in code.
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("QuickAddPanel is made in code only")
    }

    override var canBecomeKey: Bool { true }

    /// The panel takes the keyboard, never the role of the app's main window.
    override var canBecomeMain: Bool { false }

    /// AppKit's name for Esc: the key goes up from the text field to the
    /// window when nothing below handles it.
    override func cancelOperation(_ sender: Any?) {
        onCancel()
    }

    /// A key that no view took: the window itself has the keyboard, with no
    /// field to type in (signed out, step 5.3). AppKit's default only beeps
    /// then, so Esc would not close the popup. `interpretKeyEvents` asks the
    /// system's key bindings what the key means: Esc and ⌘. become
    /// `cancelOperation(_:)`, the rest still beeps. A text field that has
    /// the keyboard does this itself and never sends its keys here.
    override func keyDown(with event: NSEvent) {
        interpretKeyEvents([event])
    }
}
