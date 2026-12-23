import Foundation

// What the undocumented To Do endpoint sends (design.md S5, S9), and the
// `TodoTask` made from it. Everything in this folder is internal: the rest of
// the app sees only `TodoTask`, never Substrate's shapes (§4.2).

/// A collection of the undocumented API. M0 saw `{"Value": [...]}`; third
/// parties also saw `{"value": [...]}` and a bare array (S9). All three are read.
///
/// One item that cannot be read makes the whole answer unreadable, on purpose:
/// a skipped task would leave the panel without a trace, while a decoding
/// failure is a structural failure that counts toward the fallback (§4.4).
struct SubstrateCollection<Item: Decodable>: Decodable {
    let items: [Item]
    /// The next page, when the answer is one page of several; `nil` on the
    /// last page and for a bare array. M0 saw no paging (S5). The link comes
    /// from the server: `AuthorizedClient` checks its host before sending a
    /// token there.
    let nextLink: URL?

    init(from decoder: any Decoder) throws {
        if (try? decoder.unkeyedContainer()) != nil {
            items = try decoder.singleValueContainer().decode([Item].self)
            nextLink = nil
            return
        }
        let object = try decoder.container(keyedBy: CodingKeys.self)
        items = try object.decodeIfPresent([Item].self, forKey: .capitalValue)
            ?? object.decode([Item].self, forKey: .value)

        // No next-page link was ever seen, so its exact name is unknown.
        // OData, which Graph and Outlook's REST API speak, writes
        // `@odata.nextLink`, and this API changes the case of its keys (S9).
        // Any key that ends in "nextlink", whatever its case, is taken for
        // the link: `@odata.nextLink`, `NextLink`, `nextLink`…
        let anyKeys = try decoder.container(keyedBy: AnyCodingKey.self)
        if let key = anyKeys.allKeys.first(where: { $0.stringValue.lowercased().hasSuffix("nextlink") }) {
            nextLink = try anyKeys.decodeIfPresent(URL.self, forKey: key)
        } else {
            nextLink = nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case value
        case capitalValue = "Value"
    }
}

/// A coding key for any name, so that a decoder can list the keys an object
/// has (`allKeys`) instead of looking for fixed ones.
private struct AnyCodingKey: CodingKey {
    let stringValue: String

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    // Keys of a JSON object are names, never positions.
    var intValue: Int? { nil }
    init?(intValue: Int) { nil }
}

/// A task of the My Day feed (S5). Only the fields the app reads; the whole
/// shape is in `spike/fixtures/myday_feed.json`.
///
/// The ID, the list and the title are required. Every other field is
/// optional, so that a field Microsoft drops or nulls one day costs only
/// that detail, and an enum value it adds is read as the default (S9).
struct SubstrateTask: Decodable {
    let id: String
    let listID: String
    let subject: String
    let status: String?
    let importance: String?
    let committedDay: DateTimeTimeZone?
    let committedOrder: DateTimeTimeZone?
    let dueDate: DateTimeTimeZone?
    let isReminderOn: Bool?
    let reminderDateTime: DateTimeTimeZone?
    let createdDateTime: DateTimeTimeZone?
    let recurrence: NonNull?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case listID = "ParentFolderId"
        case subject = "Subject"
        case status = "Status"
        case importance = "Importance"
        case committedDay = "CommittedDay"
        case committedOrder = "CommittedOrder"
        case dueDate = "DueDate"
        case isReminderOn = "IsReminderOn"
        case reminderDateTime = "ReminderDateTime"
        case createdDateTime = "CreatedDateTime"
        case recurrence = "Recurrence"
    }
}

extension TodoTask {
    /// A task of the feed asked for `feedDay`.
    ///
    /// The feed returns the tasks whose `CommittedDay` is that day (S5). The
    /// day is compared anyway, so that a task committed to another day is
    /// never taken for one of today's My Day.
    init(substrate task: SubstrateTask, feedDay: LocalDay) {
        self.init(
            id: task.id,
            listID: task.listID,
            title: task.subject,
            isCompleted: Self.isCompleted(status: task.status),
            importance: Importance(wireValue: task.importance),
            // Substrate writes the calendar day itself (G12): read as is,
            // where Graph needs the rule of decision 31.
            dueDay: task.dueDate?.dayAsWritten,
            reminderDate: task.reminderDateTime?.date,
            isReminderOn: task.isReminderOn ?? false,
            createdAt: task.createdDateTime?.date,
            // An order that cannot be read is no order: the task goes with
            // the unordered ones, after the others (§4.4).
            myDayOrder: task.committedOrder?.date,
            isRecurring: task.recurrence != nil,
            // `CommittedDay` is UTC midnight of the calendar day (S4).
            isInMyDay: task.committedDay?.dayAsWritten == feedDay
        )
    }
}

/// The body of the one write (S7): `{"CommittedDay": "2026-11-15",
/// "PostponedDay": null, "CommittedOrder": "2026-11-15T05:09:24Z"}` to add a
/// task to My Day, `{"CommittedDay": null}` to take it out (E5, E6).
///
/// Encoded by hand because the nulls must be written: the encoder that
/// Swift writes leaves a `nil` out, and an absent `CommittedDay` changes
/// nothing on the server.
struct CommittedDayChange: Encodable {
    /// The day to add the task to; `nil` takes it out of My Day.
    let day: LocalDay?
    /// `CommittedOrder`, sent only when given.
    let order: Date?

    func encode(to encoder: any Encoder) throws {
        var object = encoder.container(keyedBy: CodingKeys.self)
        if let day {
            try object.encode(day.isoString, forKey: .committedDay)
            // As M0 sent it (E5). Its effect was never seen: null on every
            // task read (S4).
            try object.encodeNil(forKey: .postponedDay)
        } else {
            try object.encodeNil(forKey: .committedDay)
        }
        if let order {
            // The shape the feed returns and E5 wrote: UTC, to the second.
            try object.encode(order.formatted(Date.ISO8601FormatStyle()), forKey: .committedOrder)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case committedDay = "CommittedDay"
        case postponedDay = "PostponedDay"
        case committedOrder = "CommittedOrder"
    }
}
