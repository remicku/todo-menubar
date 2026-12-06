import Foundation
import Testing
@testable import TodoCore

@Suite("LocalDay")
struct LocalDayTests {

    // MARK: From a date

    @Test("Paris just after midnight is the local day, not the UTC day")
    func parisAfterMidnight() throws {
        // 00:30 on November 15 in Paris (UTC+1) is still November 14 in UTC.
        let winter = try instant("2026-11-14T23:30:00Z")
        #expect(LocalDay(date: winter, calendar: try calendar("Europe/Paris")) == (try day(2026, 11, 15)))
        #expect(LocalDay(date: winter, calendar: try calendar("UTC")) == (try day(2026, 11, 14)))

        // 00:30 on July 14 in Paris (UTC+2).
        let summer = try instant("2026-07-13T22:30:00Z")
        #expect(LocalDay(date: summer, calendar: try calendar("Europe/Paris")) == (try day(2026, 7, 14)))
    }

    @Test("West of UTC the local day can be the day before the UTC day")
    func westOfUTC() throws {
        // 17:00 on November 14 in Los Angeles is already November 15 in UTC.
        let date = try instant("2026-11-15T01:00:00Z")
        #expect(LocalDay(date: date, calendar: try calendar("America/Los_Angeles")) == (try day(2026, 11, 14)))
    }

    @Test("Days when Paris changes to and from summer time", arguments: [
        ("2026-03-29T00:59:59Z", "2026-03-29"), // 01:59:59, last second of winter time
        ("2026-03-29T01:00:00Z", "2026-03-29"), // 03:00: the clock jumped an hour
        ("2026-03-29T21:59:59Z", "2026-03-29"), // 23:59:59, end of a 23-hour day
        ("2026-03-29T22:00:00Z", "2026-03-30"),
        ("2026-10-25T00:59:59Z", "2026-10-25"), // 02:59:59 summer time
        ("2026-10-25T01:00:00Z", "2026-10-25"), // 02:00 again, in winter time
        ("2026-10-25T22:59:59Z", "2026-10-25"), // 23:59:59, end of a 25-hour day
        ("2026-10-25T23:00:00Z", "2026-10-26"),
    ])
    func summerTimeChanges(utc: String, expected: String) throws {
        let localDay = LocalDay(date: try instant(utc), calendar: try calendar("Europe/Paris"))
        #expect(localDay.isoString == expected)
    }

    @Test("The day is Gregorian even when the calendar is not")
    func nonGregorianCalendar() throws {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        // In the Japanese calendar this is year 8 of the Reiwa era.
        let date = try instant("2026-11-14T03:00:00Z")
        #expect(LocalDay(date: date, calendar: japanese) == (try day(2026, 11, 14)))
    }

    // MARK: From year, month and day

    @Test("Only real dates are days", arguments: [
        (2026, 2, 30), (2026, 2, 29), (2026, 4, 31), (2026, 13, 1), (2026, 0, 1),
        (2026, 1, 0), (0, 1, 1), (10_000, 1, 1),
    ])
    func refusesImpossibleDates(year: Int, month: Int, day: Int) {
        #expect(LocalDay(year: year, month: month, day: day) == nil)
    }

    @Test("February 29 exists in leap years")
    func leapDay() {
        #expect(LocalDay(year: 2028, month: 2, day: 29) != nil)
    }

    // MARK: From a string

    @Test("Reads the day at the start of a date string", arguments: [
        "2026-11-14",
        "2026-11-14T00:00:00Z",
        "2026-11-14T22:00:00.0000000",
    ])
    func readsPrefix(text: String) throws {
        let expected = try day(2026, 11, 14)
        #expect(LocalDay(isoPrefix: text) == expected)
    }

    @Test("Refuses what does not start with a real day", arguments: [
        "", "garbage", "null", "2026-11", "2026-11-1", "2026/11/14", "20261114",
        "2026-11-14 00:00:00", "2026-11-145", " 2026-11-14", "+2026-11-14", "2026-1a-14",
        "2026-13-01", "2026-00-10", "2026-11-00", "2026-02-29", "2026-04-31", "0000-01-01",
        "２０２６-11-14", // full-width digits
        "٢٠٢٦-١١-١٤", // Arabic-Indic digits
    ])
    func refusesGarbage(text: String) {
        #expect(LocalDay(isoPrefix: text) == nil)
    }

    @Test("Writes YYYY-MM-DD with leading zeros")
    func isoString() throws {
        #expect(try day(2026, 3, 5).isoString == "2026-03-05")
        #expect(try day(987, 12, 31).isoString == "0987-12-31")
        #expect(try day(2026, 11, 14).description == "2026-11-14")
    }

    // MARK: Order and arithmetic

    @Test("Days sort in calendar order")
    func order() throws {
        let unsorted = [try day(2027, 1, 1), try day(2026, 11, 15), try day(2026, 12, 1), try day(2026, 11, 14)]
        let sorted = [try day(2026, 11, 14), try day(2026, 11, 15), try day(2026, 12, 1), try day(2027, 1, 1)]
        #expect(unsorted.sorted() == sorted)
        #expect(try day(2026, 11, 30) < day(2026, 12, 1))
        #expect(try !(day(2026, 11, 14) < day(2026, 11, 14)))
    }

    @Test("Moves by whole days across months, years and leap days", arguments: [
        ("2026-11-14", 1, "2026-11-15"),
        ("2026-11-14", -1, "2026-11-13"),
        ("2026-12-31", 1, "2027-01-01"),
        ("2026-02-28", 1, "2026-03-01"),
        ("2028-02-28", 1, "2028-02-29"),
        ("2026-03-28", 2, "2026-03-30"), // over the 23-hour day in Paris
        ("2026-10-24", 2, "2026-10-26"), // over the 25-hour day in Paris
        ("2026-01-01", 365, "2027-01-01"),
    ])
    func arithmetic(start: String, days: Int, end: String) throws {
        let from = try #require(LocalDay(isoPrefix: start))
        let to = try #require(LocalDay(isoPrefix: end))
        #expect(from.advanced(by: days) == to)
        #expect(from.distance(to: to) == days)
        #expect(to.distance(to: from) == -days)
    }

    // MARK: Coding

    @Test("Encodes as a YYYY-MM-DD string and decodes it back")
    func codable() throws {
        let days = [try day(2026, 11, 14), try day(2027, 1, 2)]
        let data = try JSONEncoder().encode(days)
        #expect(String(decoding: data, as: UTF8.self) == #"["2026-11-14","2027-01-02"]"#)
        #expect(try JSONDecoder().decode([LocalDay].self, from: data) == days)
    }

    @Test("Decoding refuses anything but a real YYYY-MM-DD day", arguments: [
        #"["2026-02-30"]"#,
        #"["2026-11-14T00:00:00Z"]"#,
        #"["garbage"]"#,
        #"[20261114]"#,
    ])
    func decodingRefusesGarbage(json: String) {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([LocalDay].self, from: Data(json.utf8))
        }
    }

    @Test("The start of a day is local midnight, or the first hour where summer time skips midnight", arguments: [
        ("Europe/Paris", 2026, 11, 15, "2026-11-14T23:00:00Z"),
        // Summer time: what Graph returned for June 25 in Paris (G12).
        ("Europe/Paris", 2023, 6, 25, "2023-06-24T22:00:00Z"),
        ("America/New_York", 2026, 11, 15, "2026-11-15T05:00:00Z"),
        // Summer time starts at midnight there: the day starts at 01:00.
        ("America/Santiago", 2026, 9, 6, "2026-09-06T04:00:00Z"),
        // Far east, noon in UTC is already the next day.
        ("Pacific/Auckland", 2026, 11, 15, "2026-11-14T11:00:00Z"),
        ("UTC", 2026, 11, 15, "2026-11-15T00:00:00Z"),
    ])
    func start(zone: String, year: Int, month: Int, dayOfMonth: Int, expected: String) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        #expect(try day(year, month, dayOfMonth).start(in: timeZone) == (try instant(expected)))
    }

    @Test("A date read from an API gives the same day as now would, or none outside years 1 to 9999")
    func validating() throws {
        let paris = try calendar("Europe/Paris")
        let night = try instant("2026-11-14T23:30:00Z")
        #expect(LocalDay(validating: night, calendar: paris) == LocalDay(date: night, calendar: paris))
        // Year 1 at 00:30 in UTC is still year 0 (1 BC) west of UTC.
        let firstNight = try instant("0001-01-01T00:30:00Z")
        #expect(LocalDay(validating: firstNight, calendar: try calendar("America/New_York")) == nil)
        // About year 14 700.
        #expect(LocalDay(validating: Date(timeIntervalSinceReferenceDate: 400_000_000_000), calendar: paris) == nil)
    }
}

// MARK: - Helpers

/// A day the test knows to be valid.
func day(_ year: Int, _ month: Int, _ day: Int) throws -> LocalDay {
    try #require(LocalDay(year: year, month: month, day: day))
}

/// A Gregorian calendar in the named time zone.
func calendar(_ timeZone: String) throws -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: timeZone))
    return calendar
}

/// An instant written in ISO 8601, such as `2026-11-14T23:30:00Z`.
func instant(_ text: String) throws -> Date {
    try Date(text, strategy: .iso8601)
}
