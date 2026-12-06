import Foundation

/// A calendar day (year, month, day) with no time and no time zone: "today" for
/// the person in front of the Mac, a due day, the day of My Day.
///
/// The day is always a Gregorian date, the one Microsoft's APIs exchange
/// (`2026-11-14`). A `Date` becomes a `LocalDay` only through a calendar, which
/// supplies the time zone: never through UTC, which is the wrong day for part
/// of the night (PLAN.md S5, §4.4).
public struct LocalDay: Hashable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    /// `nil` when the three values are not a real date (February 30, month 13).
    /// Years run from 1 to 9999, so that `isoString` always has four digits.
    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year),
              DateComponents(year: year, month: month, day: day).isValidDate(in: Self.utcGregorian)
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `calendar`'s time zone.
    ///
    /// Only the time zone of `calendar` is used. The components are read with a
    /// Gregorian calendar, because the system calendar can be another one: with
    /// the Japanese calendar, 2026 is year 8.
    ///
    /// Traps when the day falls outside the years 1 to 9999, which "now"
    /// never does. A date read from Microsoft goes through
    /// `init?(validating:calendar:)` instead.
    public init(date: Date, calendar: Calendar) {
        guard let localDay = LocalDay(validating: date, calendar: calendar)
        else { preconditionFailure("A Gregorian calendar returned no valid day for \(date)") }
        self = localDay
    }

    /// The day `date` falls on in `calendar`'s time zone, or `nil` when that
    /// day is outside the years 1 to 9999: for dates that come from an API,
    /// such as a reminder's.
    init?(validating date: Date, calendar: Calendar) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.era, .year, .month, .day], from: date)
        // Era 0 is before year 1, which would otherwise read as a year after it.
        guard parts.era == 1, let year = parts.year, let month = parts.month, let day = parts.day
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// Reads the day at the start of a date string: `2026-11-14` or
    /// `2026-11-14T00:00:00Z`, the shapes of Substrate's `DueDate` and
    /// `CommittedDay` (PLAN.md S4, G12). The first ten characters must be
    /// `YYYY-MM-DD` with ASCII digits; anything after them must start with `T`.
    ///
    /// Does not convert time zones: it reads the calendar day as written. That
    /// is right for those Substrate fields and wrong for Graph's `dueDateTime`,
    /// whose day is computed differently (PLAN.md decision 31).
    public init?(isoPrefix text: String) {
        let bytes = Array(text.utf8)
        guard bytes.count >= 10,
              bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-"),
              bytes.count == 10 || bytes[10] == UInt8(ascii: "T"),
              let year = Self.number(bytes[0..<4]),
              let month = Self.number(bytes[5..<7]),
              let day = Self.number(bytes[8..<10])
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// `YYYY-MM-DD`: the form the APIs and the cache use. Not for display: the
    /// app shows days through `DayText`.
    public var isoString: String {
        "\(Self.padded(year, to: 4))-\(Self.padded(month, to: 2))-\(Self.padded(day, to: 2))"
    }

    /// Noon of this day in `timeZone`. Noon, not midnight: in a few time zones a
    /// change to or from summer time skips or repeats midnight, never noon.
    func noon(in timeZone: TimeZone) -> Date {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        guard let date = gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
        else { preconditionFailure("A Gregorian calendar refused the valid day \(isoString)") }
        return date
    }

    /// The first instant of this day in `timeZone`: midnight, or the hour a
    /// change to summer time starts the day with where it skips midnight
    /// (Santiago, in September). How the To Do apps write a due date before
    /// Graph converts it to UTC (G12).
    func start(in timeZone: TimeZone) -> Date {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        return gregorian.startOfDay(for: noon(in: timeZone))
    }

    // MARK: Helpers

    /// Day arithmetic runs in UTC, where every day lasts exactly 24 hours.
    private static let utcGregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private var utcMidnight: Date {
        guard let date = Self.utcGregorian.date(from: DateComponents(year: year, month: month, day: day))
        else { preconditionFailure("A Gregorian calendar refused the valid day \(isoString)") }
        return date
    }

    /// The value of a run of ASCII digits; `nil` if any byte is not one.
    private static func number(_ digits: ArraySlice<UInt8>) -> Int? {
        var value = 0
        for byte in digits {
            guard (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) else { return nil }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
        }
        return value
    }

    /// `String(Int)` always writes ASCII digits, whatever the user's locale.
    private static func padded(_ value: Int, to width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}

// MARK: - Order and day arithmetic

// `Strideable` makes days steps on a line: `day.advanced(by: -1)` is the day
// before, `today.distance(to: day)` is how many days away `day` is. It also
// brings `Comparable`.
extension LocalDay: Strideable {
    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public func distance(to other: LocalDay) -> Int {
        guard let days = Self.utcGregorian.dateComponents([.day], from: utcMidnight, to: other.utcMidnight).day
        else { preconditionFailure("No day count between \(isoString) and \(other.isoString)") }
        return days
    }

    public func advanced(by days: Int) -> LocalDay {
        guard let date = Self.utcGregorian.date(byAdding: .day, value: days, to: utcMidnight) else {
            preconditionFailure("Cannot move \(isoString) by \(days) days")
        }
        return LocalDay(date: date, calendar: Self.utcGregorian)
    }
}

// MARK: - Coding and printing

// Encoded as the string `YYYY-MM-DD`, not as three numbers: the cache file stays
// readable, and decoding checks that the day is a real date.
extension LocalDay: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard text.utf8.count == 10, let day = LocalDay(isoPrefix: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a YYYY-MM-DD day")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(isoString)
    }
}

extension LocalDay: CustomStringConvertible {
    public var description: String { isoString }
}
