import Foundation

// Value shapes that Microsoft Graph and the undocumented To Do endpoint share.
// `Net/GraphDTO.swift` and `Substrate/SubstrateDTO.swift` read their dates,
// statuses and importances through these, so both APIs follow one set of rules.

/// A date and time as Microsoft's APIs write it (design.md G12, S9).
///
/// Graph writes an object, `{"dateTime": "2026-09-18T13:00:00.0000000",
/// "timeZone": "UTC"}` (its `dateTimeTimeZone` type), and a bare string for a
/// few fields (`createdDateTime`). Substrate writes the same object with
/// capitalized keys, or a bare string such as `"2026-11-15T05:09:24Z"`, and
/// third parties saw a field switch from one form to the other (S9). This
/// type reads all of them.
///
/// `null` is not one of its values: a field that can be null is declared
/// optional, and decoding then gives `nil` for `null` and for a missing key.
struct DateTimeTimeZone: Decodable, Hashable, Sendable {
    /// The date and time as written, such as `2026-09-18T13:00:00.0000000`.
    let text: String
    /// The zone the object form names next to `text`. Graph says `UTC` unless
    /// asked for another zone, which the app never does. `nil` for a bare string.
    let timeZone: String?

    init(text: String, timeZone: String?) {
        self.text = text
        self.timeZone = timeZone
    }

    init(from decoder: any Decoder) throws {
        if let text = try? decoder.singleValueContainer().decode(String.self) {
            self.init(text: text, timeZone: nil)
            return
        }
        let object = try decoder.container(keyedBy: CodingKeys.self)
        // Graph's keys start with a lower-case letter, Substrate's with a capital.
        let text = try object.decodeIfPresent(String.self, forKey: .dateTime)
            ?? object.decode(String.self, forKey: .capitalDateTime)
        let timeZone = try object.decodeIfPresent(String.self, forKey: .timeZone)
            ?? object.decodeIfPresent(String.self, forKey: .capitalTimeZone)
        self.init(text: text, timeZone: timeZone)
    }

    private enum CodingKeys: String, CodingKey {
        case dateTime, timeZone
        case capitalDateTime = "DateTime"
        case capitalTimeZone = "TimeZone"
    }

    /// The instant, or `nil` when `text` is not an ISO 8601 date and time, or
    /// when `timeZone` names a zone the Mac does not know (a Windows zone name).
    ///
    /// A zone written in the text itself (`Z`, `+01:00`) wins. Otherwise the
    /// time is read in `timeZone`; a bare string without a zone is read in
    /// UTC, the zone of every bare string seen in M0. The order matters: the
    /// style without a zone ignores whatever follows the seconds, a `Z` or an
    /// offset included (design.md P20), so it only gets the text the other one
    /// refused. Fractions of any length (`.807298`, `.0000000`) are read.
    var date: Date? {
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) {
            return date
        }
        guard let zone = TimeZone(identifier: timeZone ?? "UTC") else { return nil }
        let withoutZone = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: zone)
            .year().month().day()
            .dateTimeSeparator(.standard)
            .time(includingFractionalSeconds: true)
        return try? withoutZone.parse(text)
    }

    /// The calendar day at the start of `text`, read as written, with no
    /// time-zone conversion. Right for the days Substrate writes as a date or
    /// as UTC midnight: `DueDate` and `CommittedDay` (design.md S4, G12).
    var dayAsWritten: LocalDay? {
        LocalDay(isoPrefix: text)
    }

    /// The calendar day of a midnight that was converted to UTC: how Graph
    /// writes a due date, `2023-06-24T22:00:00` for June 25 in Paris (design.md
    /// G12, decision 31).
    ///
    /// The UTC day of the instant plus 12 hours gives back the day for any
    /// zone from UTC−11 to UTC+12, without knowing which zone the date was
    /// set in, so it survives travel. A date set in UTC+13 or UTC+14 comes
    /// out a day early. `nil` when the instant cannot be read or when its day
    /// falls outside the years 1 to 9999 that `LocalDay` covers.
    var dayOfMidnight: LocalDay? {
        guard let date else { return nil }
        let parts = Self.utc.dateComponents([.era, .year, .month, .day], from: date.addingTimeInterval(12 * 60 * 60))
        // Era 0 is before year 1, which `LocalDay` would take for a year after it.
        guard parts.era == 1, let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return LocalDay(year: year, month: month, day: day)
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}

/// Reads any JSON value and keeps nothing of it.
///
/// Declared optional, it tells a field that is set from one that is `null`
/// or missing, whatever the field holds: `recurrence` is an object the app
/// does not read, only whether it is there (design.md G16).
struct NonNull: Decodable, Sendable {
    init(from decoder: any Decoder) throws {}
}

extension TodoTask {
    /// Whether a task's status says it is done. Graph writes `completed`,
    /// Substrate `Completed`. Every other value, known (`notStarted`,
    /// `inProgress`, `waitingOnOthers`, `deferred`) or added by Microsoft one
    /// day, is an open task.
    static func isCompleted(status: String?) -> Bool {
        status?.lowercased() == "completed"
    }
}

extension TodoTask.Importance {
    /// Graph writes `low`, `normal`, `high`; Substrate `Low`, `Normal`, `High`.
    /// A missing or unknown value is normal importance.
    init(wireValue: String?) {
        switch wireValue?.lowercased() {
        case "low": self = .low
        case "high": self = .high
        default: self = .normal
        }
    }
}
