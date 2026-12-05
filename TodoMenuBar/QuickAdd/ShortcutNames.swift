// `.control` and `.option` are AppKit's `NSEvent.ModifierFlags`. The target
// has "member import visibility" on: a member is usable only in a file that
// imports the module defining it.
import AppKit
import KeyboardShortcuts

/// The app's global keyboard shortcuts (PLAN.md decision 11, step 5.1).
///
/// KeyboardShortcuts registers each one as a Carbon hot key: it works from
/// any app, inside the sandbox, without asking for a permission (no
/// Accessibility or Input Monitoring prompt, PLAN.md M9). The library keeps
/// the shortcut in `UserDefaults`, under `KeyboardShortcuts_<name>`, and its
/// `Recorder` (in the settings) changes it there; the hot key follows at once.
extension KeyboardShortcuts.Name {
    /// Opens the quick-add popup (PLAN.md §3.2). ⌃⌥T by default (§0).
    ///
    /// `initial` is the library's 3.x name for the default (`default:` is
    /// deprecated). It is written to `UserDefaults` only when nothing is
    /// stored yet, the first time this name is used. A shortcut recorded
    /// later, or cleared with the recorder's ✕, stays as the person left it
    /// across restarts: it never comes back to ⌃⌥T by itself.
    ///
    /// `.t` is a key position, not a letter: Carbon hot keys use the key
    /// codes of the US layout. On a French AZERTY keyboard the T key is in
    /// the same place, so the shortcut is ⌃⌥T there too.
    static let quickAdd = Self("quickAdd", initial: .init(.t, modifiers: [.control, .option]))
}
