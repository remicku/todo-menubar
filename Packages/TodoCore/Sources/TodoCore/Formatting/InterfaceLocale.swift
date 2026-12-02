import Foundation

extension Locale {
    /// The locale that writes dates for an app whose UI is in `identifier`, for
    /// a user whose own settings are `regional` (the app passes `.current`).
    ///
    /// macOS picks the UI language among the app's translations
    /// (`Bundle.main.preferredLocalizations`). It differs from the system
    /// language when the app has no translation for that one: on a German Mac
    /// the UI falls back to English, and formatting with `Locale.current` would
    /// mix the two, "Due gestern". This locale speaks the UI language and keeps
    /// the user's region and preferences (clock, calendar, first weekday), so an
    /// English UI in France still writes 13:00.
    ///
    /// When `regional` already speaks the UI language, it is returned unchanged.
    ///
    /// - Parameter identifier: a localization of the app: `en`, `fr`, `pt-BR`…
    public init(interfaceLanguage identifier: String, regionalSettings regional: Locale) {
        let wanted = Locale.Language.Components(identifier: identifier)
        if wanted.languageCode == regional.language.languageCode,
           wanted.script == nil || wanted.script == regional.language.script {
            self = regional
            return
        }
        var components = Locale.Components(locale: regional)
        components.languageComponents.languageCode = wanted.languageCode
        // A script belongs to its language (Serbian in Cyrillic): never keep the
        // user's one for another language.
        components.languageComponents.script = wanted.script
        // The region stays the user's, unless the translation names its own (`pt-BR`).
        if let region = wanted.region {
            components.languageComponents.region = region
        }
        self.init(components: components)
    }
}
