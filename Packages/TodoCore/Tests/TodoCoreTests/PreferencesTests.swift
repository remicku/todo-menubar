import Foundation
import Testing
@testable import TodoCore

@MainActor
@Suite("Preferences")
struct PreferencesTests {
    /// A `UserDefaults` of its own, emptied when the test ends.
    final class Defaults {
        let name = "TodoCoreTests.\(UUID().uuidString)"
        let defaults: UserDefaults

        init() throws {
            defaults = try #require(UserDefaults(suiteName: name))
        }

        deinit {
            defaults.removePersistentDomain(forName: name)
        }
    }

    @Test("My Day until the person chooses; the choice outlives a quit")
    func todaySource() throws {
        let store = try Defaults()
        let preferences = Preferences(defaults: store.defaults)
        #expect(preferences.todaySource == .myDay)

        preferences.todaySource = .dueDate

        #expect(Preferences(defaults: store.defaults).todaySource == .dueDate)
        preferences.todaySource = .myDay
        #expect(Preferences(defaults: store.defaults).todaySource == .myDay)
    }

    @Test("A value written by another version reads as the default")
    func unknownValue() throws {
        let store = try Defaults()
        store.defaults.set("somewhereElse", forKey: "todaySource")

        #expect(Preferences(defaults: store.defaults).todaySource == .myDay)
    }

    @Test("Until the person chooses: the default list, tasks due today and completed tasks shown, no count in the menu bar")
    func displayDefaults() throws {
        let store = try Defaults()
        let preferences = Preferences(defaults: store.defaults)

        #expect(preferences.newTaskList == nil)
        #expect(preferences.includesDueTasks)
        #expect(preferences.showsCompletedTasks)
        #expect(!preferences.showsCountInMenuBar)
    }

    @Test("Each switch outlives a quit, both ways")
    func switches() throws {
        let store = try Defaults()
        let preferences = Preferences(defaults: store.defaults)

        preferences.includesDueTasks = false
        preferences.showsCompletedTasks = false
        preferences.showsCountInMenuBar = true

        var relaunched = Preferences(defaults: store.defaults)
        #expect(!relaunched.includesDueTasks)
        #expect(!relaunched.showsCompletedTasks)
        #expect(relaunched.showsCountInMenuBar)

        preferences.includesDueTasks = true
        preferences.showsCompletedTasks = true
        preferences.showsCountInMenuBar = false

        relaunched = Preferences(defaults: store.defaults)
        #expect(relaunched.includesDueTasks)
        #expect(relaunched.showsCompletedTasks)
        #expect(!relaunched.showsCountInMenuBar)
    }

    @Test("The list for new tasks comes back with its name; back to the default list, nothing is kept")
    func newTaskList() throws {
        let store = try Defaults()
        let preferences = Preferences(defaults: store.defaults)
        let list = TaskList(id: "fake-id-0007", name: "List 7", wellKnown: nil)

        preferences.newTaskList = list

        #expect(Preferences(defaults: store.defaults).newTaskList == list)
        preferences.newTaskList = nil
        #expect(Preferences(defaults: store.defaults).newTaskList == nil)
        #expect(store.defaults.object(forKey: "newTaskList") == nil)
    }

    @Test("A value of another type reads as the default")
    func wrongTypes() throws {
        let store = try Defaults()
        store.defaults.set("no", forKey: "includesDueTasks")
        store.defaults.set(Data("not a list".utf8), forKey: "newTaskList")
        store.defaults.set("yes", forKey: "showsCountInMenuBar")

        let preferences = Preferences(defaults: store.defaults)

        #expect(preferences.includesDueTasks)
        #expect(preferences.newTaskList == nil)
        #expect(!preferences.showsCountInMenuBar)
    }
}
