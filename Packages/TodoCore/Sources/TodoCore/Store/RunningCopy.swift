import Foundation

/// A copy of the app that macOS lists as running: its process, and when it
/// started (PLAN.md step 6.4).
///
/// Several copies of the app can sit on the disk: the one in /Applications,
/// the Debug build of `make run`, the builds of Xcode. macOS runs each copy
/// that is opened, even with the same bundle identifier. Two copies at once
/// would share the token, the cache and the outbox, both poll Microsoft, and
/// could both send the same queued change, creating a task twice. So only one
/// runs: the one that started first. The app target asks macOS for the list
/// at launch, and this type decides.
public struct RunningCopy: Equatable, Sendable {
    public var processID: Int32
    /// `nil` when macOS does not say.
    public var launchDate: Date?

    public init(processID: Int32, launchDate: Date?) {
        self.processID = processID
        self.launchDate = launchDate
    }

    /// Whether this copy must quit, given the copies macOS lists as running
    /// with the same bundle identifier: it must when another one started
    /// first. The list may hold this copy too: a copy never started before
    /// itself.
    ///
    /// Two copies that start together (an open at login, and macOS reopening
    /// the apps of the last session) each see the other. The order is the
    /// same seen from both, so exactly one of them quits.
    public func mustQuit(seeing running: [RunningCopy]) -> Bool {
        running.contains { $0.started(before: self) }
    }

    /// The earlier launch date first. With the same date, or one missing,
    /// the lower process ID, which macOS hands out in increasing order.
    func started(before other: RunningCopy) -> Bool {
        if let mine = launchDate, let theirs = other.launchDate, mine != theirs {
            return mine < theirs
        }
        return processID < other.processID
    }
}
