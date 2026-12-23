import Foundation

/// Writes days as text for one locale and one calendar, with the system
/// formatters only (design.md decision 19, P7). No word of any language is
/// written here: "yesterday", "hier" or "November" all come from Foundation.
///
/// The app passes the locale of its UI language and `Calendar.current`; tests
/// pass fixed ones, so the same code is checked in English and in French.
public struct DayText: Sendable {
    public let locale: Locale
    public let calendar: Calendar

    public init(locale: Locale, calendar: Calendar) {
        self.locale = locale
        self.calendar = calendar
    }

    /// The panel header: weekday, day and month, "Saturday, November 14" or
    /// "Samedi 14 novembre".
    public func header(for day: LocalDay) -> String {
        var style = dateStyle.weekday(.wide).day().month(.wide)
        // The header stands alone, so French capitalizes the weekday ("Samedi").
        style.capitalizationContext = .standalone
        return style.format(day.noon(in: calendar.timeZone))
    }

    /// The day as it reads inside a sentence such as "Due %@": "yesterday",
    /// "today" or "tomorrow" for the three days around `today`, otherwise a
    /// short date, "Fri, Nov 20" or "ven. 20 nov.", with the year when it is
    /// not the year of `today`.
    ///
    /// Only those three days get a word, in every language: the formatter also
    /// knows "avant-hier" in French, which English has no single word for.
    public func relative(_ day: LocalDay, today: LocalDay) -> String {
        let date = day.noon(in: calendar.timeZone)
        let todayDate = today.noon(in: calendar.timeZone)
        if abs(today.distance(to: day)) <= 1 {
            // Trap: an anchored style describes its *anchor* as seen from the
            // date it formats. So the anchor is `day`, and the input is today.
            let style = Date.AnchoredRelativeFormatStyle(
                anchor: date,
                allowedFields: [.day],
                presentation: .named,
                unitsStyle: .wide,
                locale: locale,
                calendar: calendar,
                capitalizationContext: .middleOfSentence
            )
            return style.format(todayDate)
        }
        var style = dateStyle.weekday(.abbreviated).day().month(.abbreviated)
        // The year as the user's calendar counts it, which need not be Gregorian.
        if calendar.component(.year, from: date) != calendar.component(.year, from: todayDate) {
            style = style.year()
        }
        style.capitalizationContext = .middleOfSentence
        return style.format(date)
    }

    /// The base style: no field yet, this locale, calendar and time zone.
    private var dateStyle: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }
}
