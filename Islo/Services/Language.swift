import Foundation
import Observation

/// The languages Islo speaks.
nonisolated enum Language: String, CaseIterable, Sendable {
    case english = "en", portuguese = "pt-BR", spanish = "es", french = "fr", german = "de", italian = "it"

    /// Each one in its own words, so you can find yours whatever the app is showing.
    var name: String {
        switch self {
        case .english: "English"
        case .portuguese: "Português (Brasil)"
        case .spanish: "Español"
        case .french: "Français"
        case .german: "Deutsch"
        case .italian: "Italiano"
        }
    }

    /// The best match for a list of preferred languages, or English when Islo speaks none of them.
    static func best(for preferences: [String]) -> Language {
        // Compares languages without their regions, so European Portuguese gets the Brazilian text rather than English.
        preferences.lazy.compactMap { preference in
            let code = Locale.Language(identifier: preference).languageCode
            return allCases.first { Locale.Language(identifier: $0.rawValue).languageCode == code }
        }.first ?? .english
    }

    /// Dates and numbers in this language, keeping the Mac's region and its 12 or 24 hour clock.
    func locale(keeping system: Locale = .current) -> Locale {
        var parts = Locale.Components(locale: system)
        let language = Locale.Language(identifier: rawValue)
        guard parts.languageComponents.languageCode != language.languageCode else { return system }
        parts.languageComponents = Locale.Language.Components(languageCode: language.languageCode, region: system.region ?? language.region)
        return Locale(components: parts)
    }
}

/// The language on screen. Views that show text from `L` redraw by themselves when it changes.
@Observable
nonisolated final class Localizer: @unchecked Sendable {
    // Unchecked, because it only changes on the main thread and everything that shows text runs there too.
    static let shared = Localizer()

    /// Nil follows the Mac.
    private(set) var choice: Language?
    private(set) var bundle: Bundle = .main
    private(set) var locale: Locale = .current

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let domain: String

    /// The choice is kept where macOS keeps it, so it's the same setting as Language & Region, Applications in System Settings.
    init(defaults: UserDefaults = .standard, domain: String = Bundle.main.bundleIdentifier ?? "Islo") {
        (self.defaults, self.domain) = (defaults, domain)
        choice = (defaults.persistentDomain(forName: domain)?["AppleLanguages"] as? [String]).map(Language.best)
        load()
    }

    var language: Language { choice ?? systemLanguage }

    var systemLanguage: Language {
        Language.best(for: defaults.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String] ?? [])
    }

    func choose(_ new: Language?) {
        if let new { defaults.set([new.rawValue], forKey: "AppleLanguages") } else { defaults.removeObject(forKey: "AppleLanguages") }
        show(new)
    }

    /// Changes the language without remembering it.
    func show(_ new: Language?) {
        choice = new
        load()
    }

    private func load() {
        bundle = Self.bundle(for: language)
        locale = language.locale()
    }

    static func bundle(for language: Language) -> Bundle {
        Bundle.main.url(forResource: language.rawValue, withExtension: "lproj").flatMap(Bundle.init(url:)) ?? .main
    }
}

/// Text in the language Islo is set to.
nonisolated func L(_ key: String.LocalizationValue) -> String {
    let localizer = Localizer.shared
    return String(localized: key, bundle: localizer.bundle, locale: localizer.locale)
}
