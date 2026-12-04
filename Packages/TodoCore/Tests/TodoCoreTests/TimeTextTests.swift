import Foundation
import Testing
import TodoCore

@Suite("TimeText")
struct TimeTextTests {

    // MARK: Time of day

    @Test("A time of day follows the language's clock")
    func time() throws {
        // 14:00 in Paris.
        let date = try instant("2026-11-14T13:00:00Z")
        let english = try timeText("en_US", "Europe/Paris").time(date)
        #expect(english.contains("2:00"))
        #expect(english.contains("PM"))
        #expect(try timeText("fr_FR", "Europe/Paris").time(date) == "14:00")
    }

    @Test("The time is read in the calendar's time zone")
    func timeZone() throws {
        let date = try instant("2026-11-14T13:00:00Z")
        #expect(try timeText("fr_FR", "America/New_York").time(date) == "8:00")
    }

    // MARK: Relative time

    // French puts a no-break space (U+00A0) between the number and the unit,
    // so that a line never ends between them.
    @Test("Seconds and minutes ago, in the language of the UI", arguments: [
        ("en_US", 12.0, "12 sec. ago"),
        ("en_US", 75.0, "1 min. ago"),
        ("fr_FR", 12.0, "il y a 12\u{00A0}s"),
        ("fr_FR", 600.0, "il y a 10\u{00A0}min"),
    ])
    func ago(locale: String, seconds: Double, expected: String) throws {
        let now = try instant("2026-11-14T13:00:00Z")
        let text = try timeText(locale, "Europe/Paris").relative(now.addingTimeInterval(-seconds), now: now)
        #expect(text == expected)
    }

    @Test("A time to come is \"in …\"", arguments: [
        ("en_US", "in 30 sec."),
        ("fr_FR", "dans 30\u{00A0}s"),
    ])
    func ahead(locale: String, expected: String) throws {
        let now = try instant("2026-11-14T13:00:00Z")
        #expect(try timeText(locale, "Europe/Paris").relative(now.addingTimeInterval(30), now: now) == expected)
    }

    @Test("Within a second it is \"now\", never \"in 0 sec.\"", arguments: [
        ("en_US", "now"),
        ("fr_FR", "maintenant"),
    ])
    func now(locale: String, expected: String) throws {
        let now = try instant("2026-11-14T13:00:00Z")
        let text = try timeText(locale, "Europe/Paris")
        #expect(text.relative(now, now: now) == expected)
        #expect(text.relative(now.addingTimeInterval(0.4), now: now) == expected)
        #expect(text.relative(now.addingTimeInterval(-0.4), now: now) == expected)
    }

    // MARK: Helpers

    /// A `TimeText` for a locale, with a Gregorian calendar in a time zone.
    func timeText(_ locale: String, _ timeZone: String) throws -> TimeText {
        var gregorian = try calendar(timeZone)
        gregorian.locale = Locale(identifier: locale)
        return TimeText(locale: Locale(identifier: locale), calendar: gregorian)
    }
}
