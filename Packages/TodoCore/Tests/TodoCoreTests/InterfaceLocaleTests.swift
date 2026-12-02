import Foundation
import Testing
import TodoCore

@Suite("Interface locale")
struct InterfaceLocaleTests {

    @Test("A user who speaks the UI language keeps their locale as it is", arguments: [
        ("fr", "fr_CA"),
        ("en", "en_GB"),
        ("fr", "fr_FR@hours=h12"),
    ])
    func sameLanguage(language: String, regional: String) {
        let locale = Locale(interfaceLanguage: language, regionalSettings: Locale(identifier: regional))
        #expect(locale.identifier == regional)
    }

    @Test("On a German Mac with an English UI, a due day reads in English")
    func untranslatedSystemLanguage() throws {
        let locale = Locale(interfaceLanguage: "en", regionalSettings: Locale(identifier: "de_DE"))
        #expect(locale.language.languageCode == .english)
        #expect(locale.region == Locale.Region("DE"))

        var gregorian = try calendar("Europe/Berlin")
        gregorian.locale = locale
        let text = DayText(locale: locale, calendar: gregorian)
        let today = try day(2026, 11, 14)
        #expect(text.relative(today.advanced(by: -1), today: today) == "yesterday")
    }

    @Test("The user's region and preferences survive the change of language")
    func preferencesKept() {
        // An English UI in France keeps the 24-hour clock of France.
        let inFrance = Locale(interfaceLanguage: "en", regionalSettings: Locale(identifier: "fr_FR"))
        #expect(inFrance.region == Locale.Region("FR"))
        #expect(inFrance.hourCycle == .zeroToTwentyThree)

        // Choices made in System Settings travel as locale keywords.
        let twelveHours = Locale(interfaceLanguage: "en", regionalSettings: Locale(identifier: "fr_FR@hours=h12"))
        #expect(twelveHours.hourCycle == .oneToTwelve)
        let japanese = Locale(interfaceLanguage: "fr", regionalSettings: Locale(identifier: "en_US@calendar=japanese"))
        #expect(japanese.calendar.identifier == .japanese)
    }

    @Test("The script of the user's language is dropped")
    func scriptDropped() {
        let locale = Locale(interfaceLanguage: "en", regionalSettings: Locale(identifier: "sr_Cyrl_RS"))
        #expect(locale.language.languageCode == .english)
        #expect(locale.language.script == .latin)
        #expect(locale.region == Locale.Region("RS"))
    }

    @Test("A translation that names a region brings it")
    func translationRegion() {
        let locale = Locale(interfaceLanguage: "pt-BR", regionalSettings: Locale(identifier: "fr_FR"))
        #expect(locale.language.languageCode == .portuguese)
        #expect(locale.region == Locale.Region("BR"))
    }
}
