import Foundation
import Observation
import os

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
/// Step 6.2 made it for the source of today's tasks; step 6.3 added the
/// others. `@MainActor @Observable`, like the stores: the settings window
/// binds its controls to it, the panel and the menu-bar icon read it, and
/// `AppEnvironment` hands each change that concerns a refresh to the sync
/// engine.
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

    /// "New tasks go to": a list the person made, or `nil` for the built-in
    /// "Tasks" list, Graph's `defaultList` (G5), until the person picks
    /// another. Kept with its name, so that the settings can show the
    /// choice before they have read the lists.
    ///
    /// A task added in the panel or the popup records the list chosen at
    /// that moment (`TodayStore.add(title:)`); one that no longer exists
    /// when the task is sent gives way to the default list
    /// (`GraphAPI.newTaskListID(chosen:)`).
    public var newTaskList: TaskList? {
        didSet {
            guard let newTaskList else {
                defaults.removeObject(forKey: Key.newTaskList)
                return
            }
            do {
                defaults.set(try JSONEncoder().encode(newTaskList), forKey: Key.newTaskList)
            } catch {
                // A list is two strings: this does not happen. Logged all
                // the same, without the list's name.
                Self.logger.error("list for new tasks not saved: \(AccessCheck.summary(of: error), privacy: .public)")
            }
        }
    }

    /// "Include tasks due today": the tasks due today that are not in My
    /// Day, which the official apps show in it (§4.4, decision 24). On
    /// until the person turns it off. Means nothing while `todaySource` is
    /// `.dueDate`, which lists them anyway.
    public var includesDueTasks: Bool {
        didSet {
            defaults.set(includesDueTasks, forKey: Key.includesDueTasks)
        }
    }

    /// "Show completed tasks": the panel's "Completed" section. On until
    /// the person turns it off.
    public var showsCompletedTasks: Bool {
        didSet {
            defaults.set(showsCompletedTasks, forKey: Key.showsCompletedTasks)
        }
    }

    /// "Show the remaining count in the menu bar": the number of the
    /// panel's header ("3 remaining") next to the icon. Off until the
    /// person turns it on.
    public var showsCountInMenuBar: Bool {
        didSet {
            defaults.set(showsCountInMenuBar, forKey: Key.showsCountInMenuBar)
        }
    }

    /// Not observed: only the values above are.
    @ObservationIgnored private let defaults: UserDefaults

    /// The names in `UserDefaults`. Renaming one loses its stored value.
    private enum Key {
        static let todaySource = "todaySource"
        static let newTaskList = "newTaskList"
        static let includesDueTasks = "includesDueTasks"
        static let showsCompletedTasks = "showsCompletedTasks"
        static let showsCountInMenuBar = "showsCountInMenuBar"
    }

    /// The subsystem is the app's bundle identifier (decision 22).
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "Preferences"
    )

    /// Reads the settings saved in `defaults`; a value missing or unknown
    /// (written by another version) gives the default.
    ///
    /// - Parameter defaults: `.standard` in the app; tests pass a suite of
    ///   their own.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        todaySource = defaults.string(forKey: Key.todaySource).flatMap(TodaySource.init(rawValue:)) ?? .myDay
        newTaskList = defaults.data(forKey: Key.newTaskList).flatMap { try? JSONDecoder().decode(TaskList.self, from: $0) }
        // `bool(forKey:)` reads a missing value as `false`: a setting that
        // starts on is read as an object, and anything but a Boolean is
        // missing.
        includesDueTasks = defaults.object(forKey: Key.includesDueTasks) as? Bool ?? true
        showsCompletedTasks = defaults.object(forKey: Key.showsCompletedTasks) as? Bool ?? true
        showsCountInMenuBar = defaults.object(forKey: Key.showsCountInMenuBar) as? Bool ?? false
    }
}
