import Foundation
import Testing
import TodoCore

@Suite("DayText")
struct DayTextTests {

    /// Time zones at both ends of the clock and Paris: the text must name the
    /// same day in all of them.
    static let timeZones = ["Europe/Paris", "Pacific/Kiritimati", "Pacific/Pago_Pago"]

    // MARK: Header

    @Test("The header has the weekday, the day and the month in the UI language", arguments: [
        ("en_US", "Saturday", "November"),
        ("fr_FR", "Samedi", "novembre"), // capitalized: the header stands alone
    ], timeZones)
    func header(language: (locale: String, weekday: String, month: String), timeZone: String) throws {
        let header = try dayText(language.locale, timeZone).header(for: day(2026, 11, 14))
        #expect(header.contains(language.weekday))
        #expect(header.contains("14"))
        #expect(header.contains(language.month))
    }

    // MARK: Relative day

    @Test("Yesterday, today and tomorrow are words of the language", arguments: [
        ("en_US", ["yesterday", "today", "tomorrow"]),
        ("fr_FR", ["hier", "aujourd’hui", "demain"]),
    ], timeZones)
    func namedDays(language: (locale: String, words: [String]), timeZone: String) throws {
        let text = try dayText(language.locale, timeZone)
        let today = try day(2026, 11, 14)
        let words = (-1...1).map { text.relative(today.advanced(by: $0), today: today) }
        #expect(words == language.words)
    }

    @Test("The named days hold on the days Paris changes to and from summer time", arguments: [
        "2026-03-29", "2026-10-25",
    ])
    func namedDaysAroundSummerTime(changeDay: String) throws {
        let text = try dayText("en_US", "Europe/Paris")
        let change = try #require(LocalDay(isoPrefix: changeDay))
        #expect(text.relative(change, today: change.advanced(by: -1)) == "tomorrow")
        #expect(text.relative(change, today: change) == "today")
        #expect(text.relative(change, today: change.advanced(by: 1)) == "yesterday")
        #expect(text.relative(change.advanced(by: -1), today: change) == "yesterday")
        #expect(text.relative(change.advanced(by: 1), today: change) == "tomorrow")
    }

    @Test("Other days are a short date without the year", arguments: [
        ("en_US", "Nov"),
        ("fr_FR", "nov."),
    ])
    func shortDate(locale: String, month: String) throws {
        let text = try dayText(locale, "Europe/Paris")
        let today = try day(2026, 11, 14)
        for offset in [-2, 2, 6] {
            let day = today.advanced(by: offset)
            let result = text.relative(day, today: today)
            #expect(result.contains(month))
            #expect(result.contains(String(day.day)))
            #expect(!result.contains("2026"))
        }
    }

    @Test("Only three days get a word: two days away is a date in French too")
    func noFourthWord() throws {
        let text = try dayText("fr_FR", "Europe/Paris")
        let today = try day(2026, 11, 14)
        // The formatter would say "avant-hier" and "après-demain".
        #expect(!text.relative(today.advanced(by: -2), today: today).contains("hier"))
        #expect(!text.relative(today.advanced(by: 2), today: today).contains("demain"))
    }

    @Test("A day in another year shows its year", arguments: ["en_US", "fr_FR"])
    func otherYear(locale: String) throws {
        let text = try dayText(locale, "Europe/Paris")
        #expect(text.relative(try day(2027, 1, 5), today: try day(2026, 12, 30)).contains("2027"))
        #expect(text.relative(try day(2025, 12, 28), today: try day(2026, 1, 2)).contains("2025"))
    }

    // MARK: Helpers

    /// A `DayText` for a locale, with a Gregorian calendar in a time zone.
    func dayText(_ locale: String, _ timeZone: String) throws -> DayText {
        var gregorian = try calendar(timeZone)
        gregorian.locale = Locale(identifier: locale)
        return DayText(locale: Locale(identifier: locale), calendar: gregorian)
    }
}
