import Foundation

/// A language that can be chosen to be listened for. Regions are left to Wisp, except where they tell languages apart that are written the
/// same and sound different, as with Chinese.
public struct ListeningLanguage: Identifiable, Hashable, Sendable {
    /// What is saved, such as "de" or "zh-TW".
    public let id: String
    /// In English, like everything in the panel.
    public let name: String
    /// The ways in which macOS offers it: first the person's own region, then the most common one, then all others.
    public let locales: [Locale]

    /// What macOS offers, one entry for each language, by name.
    public static func all(offered: some Sequence<Locale>, preferred: [String], current: Locale) -> [ListeningLanguage] {
        let regions = preferred.map(Locale.init(identifier:)) + [current]
        return Dictionary(grouping: offered.filter(isWrittenAsUsual), by: id(of:))
            .map { id, locales in ListeningLanguage(id: id, name: name(ofID: id), locales: sorted(locales, regions: regions)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// "Danish", or "Chinese (Taiwan)" where that is a choice of its own.
    public static func name(of locale: Locale) -> String { name(ofID: id(of: locale)) }

    public static func name(ofID id: String) -> String { english.localizedString(forIdentifier: id) ?? id }

    static func id(of locale: Locale) -> String {
        let code = locale.language.languageCode?.identifier ?? locale.identifier
        guard code == "zh", let region = locale.region?.identifier else { return code }
        return "\(code)-\(region)"
    }

    private static let english = Locale(identifier: "en_US")

    /// macOS also offers Hindi in Latin letters, which nobody could tell from the other one by its name.
    private static func isWrittenAsUsual(_ locale: Locale) -> Bool {
        let isLatin = locale.language.script == .latin
        return locale.variant == nil && (!isLatin || Locale.Language(identifier: id(of: locale)).script == .latin)
    }

    private static func sorted(_ locales: [Locale], regions: [Locale]) -> [Locale] {
        func rank(_ locale: Locale) -> Int {
            let own = regions.firstIndex { SpokenLanguage.isSameLanguage($0, locale) && $0.region == locale.region }
            if let own { return own }
            if locale.region == regions.last?.region { return regions.count }
            return isMostCommon(locale) ? regions.count + 1 : regions.count + 2
        }
        return locales.map { (rank($0), $0.identifier, $0) }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    private static func isMostCommon(_ locale: Locale) -> Bool {
        let code = locale.language.languageCode?.identifier ?? ""
        return Locale(identifier: Locale.Language(identifier: code).maximalIdentifier).region == locale.region
    }
}

extension SpokenLanguage {
    /// The language that was chosen, with the person's own region if they have one for it, and otherwise the person's own language.
    public static func user(chosen: String?, preferred: [String], current: Locale) -> Locale {
        guard let chosen else { return user(preferred: preferred, current: current) }
        let own = (preferred.map(Locale.init(identifier:)) + [current]).first { ListeningLanguage.id(of: $0) == chosen }
        return own ?? Locale(identifier: Locale.Language(identifier: chosen).maximalIdentifier)
    }
}
