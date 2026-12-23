import Foundation
import Testing
@testable import TodoCore

@Suite("Dates and values from Microsoft")
struct WireValuesTests {

    // MARK: Dates

    @Test("Graph's object, Substrate's object and a bare string give the same instant", arguments: [
        #"{"dateTime": "2026-09-18T13:00:00.0000000", "timeZone": "UTC"}"#,
        #"{"DateTime": "2026-09-18T13:00:00.0000000", "TimeZone": "UTC"}"#,
        #""2026-09-18T13:00:00Z""#,
        #""2026-09-18T13:00:00.0000000""#, // a bare string without a zone is UTC
        #""2026-09-18T15:00:00+02:00""#,
    ])
    func shapes(json: String) throws {
        let value = try #require(try decode(DateTimeTimeZone.self, json))
        #expect(value.date == (try instant("2026-09-18T13:00:00Z")))
    }

    @Test("Fractions of seconds of any length are read", arguments: [
        "2026-02-07T17:52:25.807298Z", // Graph, six digits
        "2026-11-14T23:24:46.8330981Z", // Substrate, seven digits
        "2026-11-15T05:09:24Z",
    ])
    func fractions(text: String) throws {
        #expect(DateTimeTimeZone(text: text, timeZone: nil).date == (try instant(text)))
    }

    @Test("A zone written in the text wins over the zone named next to it")
    func zoneInText() throws {
        // The style without a zone would read this as midnight in Paris (design.md P20).
        let value = DateTimeTimeZone(text: "2026-11-15T00:00:00+05:00", timeZone: "Europe/Paris")
        #expect(value.date == (try instant("2026-11-14T19:00:00Z")))
    }

    @Test("A time without a zone is read in the named zone")
    func namedZone() throws {
        let value = DateTimeTimeZone(text: "2023-06-25T00:00:00.0000000", timeZone: "Europe/Paris")
        #expect(value.date == (try instant("2023-06-24T22:00:00Z")))
        // Decision 31 gives the same day whatever the zone.
        #expect(value.dayOfMidnight == (try day(2023, 6, 25)))
    }

    @Test("An unknown zone or a text that is not a date gives no instant", arguments: [
        ("2026-11-15T00:00:00.0000000", "Romance Standard Time"),
        ("2026-11-15T00:00:00.0000000", "utc"), // zone names are case-sensitive
        ("garbage", "UTC"),
        ("2026-11-15", "UTC"),
    ])
    func noInstant(text: String, timeZone: String) {
        #expect(DateTimeTimeZone(text: text, timeZone: timeZone).date == nil)
    }

    @Test("The day as written ignores the time and the zone", arguments: [
        ("2026-11-15", nil),
        ("2026-11-15T00:00:00Z", nil),
        ("2026-11-15T00:00:00.0000000", "UTC"),
        ("2026-11-15T00:00:00.0000000", "Romance Standard Time"),
    ])
    func dayAsWritten(text: String, timeZone: String?) throws {
        #expect(DateTimeTimeZone(text: text, timeZone: timeZone).dayAsWritten == (try day(2026, 11, 15)))
    }

    @Test("null and a missing key are no date; other values are errors")
    func nullAndErrors() throws {
        #expect(try decode(DateTimeTimeZone.self, "null") == nil)
        #expect(try decode(DateTimeTimeZone.self, nil) == nil)
        #expect(throws: DecodingError.self) { try decode(DateTimeTimeZone.self, "5") }
        #expect(throws: DecodingError.self) { try decode(DateTimeTimeZone.self, #"{"timeZone": "UTC"}"#) }
    }

    // MARK: Other values

    @Test("NonNull tells a value from null or a missing key")
    func nonNull() throws {
        #expect(try decode(NonNull.self, "null") == nil)
        #expect(try decode(NonNull.self, nil) == nil)
        for json in [#"{"RecurrenceType": "Weekly"}"#, "[]", #""text""#, "0", "false"] {
            #expect(try decode(NonNull.self, json) != nil)
        }
    }

    @Test("Only a completed status is done, in either API's spelling", arguments: [
        ("completed" as String?, true), ("Completed", true),
        ("notStarted", false), ("NotStarted", false), ("inProgress", false),
        ("waitingOnOthers", false), ("deferred", false), ("", false), (nil, false),
    ])
    func status(value: String?, isCompleted: Bool) {
        #expect(TodoTask.isCompleted(status: value) == isCompleted)
    }

    @Test("Importance in either API's spelling", arguments: [
        ("low" as String?, TodoTask.Importance.low), ("Low", .low),
        ("normal", .normal), ("Normal", .normal),
        ("high", .high), ("High", .high),
        ("", .normal), (nil, .normal),
    ])
    func importance(value: String?, expected: TodoTask.Importance) {
        #expect(TodoTask.Importance(wireValue: value) == expected)
    }
}

// MARK: - Helpers

/// Decodes `json` as the field `value` of an object, the way the DTOs read
/// their optional fields. `nil` leaves the key out.
private func decode<Value: Decodable>(_ type: Value.Type, _ json: String?) throws -> Value? {
    let object = json.map { #"{"value": \#($0)}"# } ?? "{}"
    return try JSONDecoder().decode(Holder<Value>.self, from: Data(object.utf8)).value
}

private struct Holder<Value: Decodable>: Decodable {
    let value: Value?
}
