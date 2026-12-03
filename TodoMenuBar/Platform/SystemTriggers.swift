import AppKit
import Network
import TodoCore

/// Tells the sync engine about the Mac's own events (PLAN.md §4.5): a wake
/// from sleep, a new calendar day, the network coming and going.
///
/// Each event is an async sequence that the app reads for as long as it
/// runs; what to do with it (refresh at once, say "Offline"…) is decided by
/// `SyncEngine`, where it is tested. This file is only the glue.
final class SystemTriggers {
    private let tasks: [Task<Void, Never>]

    init(engine: SyncEngine) {
        tasks = [
            // Whatever changed during sleep is unknown: read it again.
            Task {
                for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification) {
                    // In a task of its own, so that the loop does not wait
                    // for the refresh to end before it reads the next event.
                    Task { await engine.refresh(reason: .wake) }
                }
            },
            // Posted at midnight, and when a change to the clock or the time
            // zone changes the day.
            Task {
                for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) {
                    Task { await engine.refresh(reason: .dayChanged) }
                }
            },
            // Since macOS 14, `NWPathMonitor` is an async sequence of network
            // paths: the current one at once, then each change. Read in order
            // in this loop: `networkChanged` returns without waiting for the
            // refresh it starts.
            Task {
                for await path in NWPathMonitor() {
                    await engine.networkChanged(isOnline: path.status == .satisfied)
                }
            },
        ]
    }

    deinit {
        for task in tasks {
            task.cancel()
        }
    }
}
