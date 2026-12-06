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
}
