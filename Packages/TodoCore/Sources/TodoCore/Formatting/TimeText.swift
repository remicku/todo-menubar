import Foundation

/// Writes times as text for one locale and one calendar, with the system
/// formatters only (design.md decision 19, P7), like `DayText` does for days:
/// a reminder's time, and how long ago the app synced.
///
/// The app passes the locale of its UI language and `Calendar.current`; tests
/// pass fixed ones, so the same code is checked in English and in French.
public struct TimeText: Sendable {
    public let locale: Locale
    public let calendar: Calendar

    public init(locale: Locale, calendar: Calendar) {
        self.locale = locale
        self.calendar = calendar
    }

    /// Hour and minute in the calendar's time zone: "2:00 PM" or "14:00".
    /// The locale also carries the user's choice of a 12- or 24-hour clock.
    public func time(_ date: Date) -> String {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .format(date)
    }

    /// How far `date` is from `now`, as it reads inside a sentence such as
    /// "Synced %@": "12 sec. ago", "in 30 sec.", "il y a 12 s", "dans 30 s",
    /// and "now" or "maintenant" within a second.
    ///
    /// Abbreviated units, as in the mockup of §3.1. The *named* presentation
    /// is what says "now": the numeric one writes "in 0 sec.".
    public func relative(_ date: Date, now: Date) -> String {
        // Trap (P7): an anchored style describes its *anchor* as seen from the
        // date it formats. So the anchor is `date`, and the input is `now`.
        let style = Date.AnchoredRelativeFormatStyle(
            anchor: date,
            presentation: .named,
            unitsStyle: .abbreviated,
            locale: locale,
            calendar: calendar,
            capitalizationContext: .middleOfSentence
        )
        return style.format(now)
    }
}
