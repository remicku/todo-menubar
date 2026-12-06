import Foundation
import Observation

/// Where the panel takes today's tasks from: the choice of "Today's tasks"
/// in the settings (PLAN.md §3.3, §4.4).
public enum TodaySource: String, CaseIterable, Hashable, Sendable {
    /// My Day of To Do, through the undocumented feed. If the feed breaks,
    /// the app lists the tasks due today and overdue until it works again
    /// (the automatic fallback, `FallbackPolicy`).
    case myDay
    /// The tasks due today and overdue, from the official API only: the
    /// app never asks the feed.
    case dueDate
}

/// The person's settings (PLAN.md §3.3), kept in `UserDefaults` so that they
/// outlive a quit.
///
/// Step 6.2 has the source of today's tasks; step 6.3 adds the others.
/// `@MainActor @Observable`, like the stores: the settings window binds its
/// controls to it, and `AppEnvironment` hands each change to the sync engine.
@MainActor
@Observable
public final class Preferences {
    /// "Today's tasks": My Day, or the tasks due today and overdue. My Day
    /// until the person picks the other.
    public var todaySource: TodaySource {
        didSet {
            defaults.set(todaySource.rawValue, forKey: Key.todaySource)
        }
    }

    /// Not observed: only the values above are.
    @ObservationIgnored private let defaults: UserDefaults

    /// The names in `UserDefaults`. Renaming one loses its stored value.
    private enum Key {
        static let todaySource = "todaySource"
    }

    /// Reads the settings saved in `defaults`; a value missing or unknown
    /// (written by another version) gives the default.
    ///
    /// - Parameter defaults: `.standard` in the app; tests pass a suite of
    ///   their own.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        todaySource = defaults.string(forKey: Key.todaySource).flatMap(TodaySource.init(rawValue:)) ?? .myDay
    }
}
