import Foundation
import NaturalLanguage

/// Works out which language to listen for and which one to speak. Everything happens on this Mac.
public enum SpokenLanguage {
    /// Short answers such as "OK, done." look like several languages at once, so only a clear result counts.
    private static let clearEnough = 0.9
    private static let hypotheses = 3

    /// The person's own language. `Locale.current` alone is not enough: in an app that is only translated into English
    /// it can claim English on a French Mac.
    public static func user(preferred: [String], current: Locale) -> Locale {
        preferred.first.map(Locale.init(identifier:)) ?? current
    }

    /// The locales to try for speech recognition: one group per language, in the person's order, and within a group the
    /// ones that may differ by region.
    public static func recognitionLocales(preferred: [String], current: Locale) -> [[Locale]] {
        let wanted = preferred.isEmpty ? [current] : preferred.map(Locale.init(identifier:))
        return wanted.map { locale in
            isSameLanguage(locale, current) && locale != current ? [locale, current] : [locale]
        }
    }

    /// The language a text is written in, with its most common region, or `user` when that is the same language or the
    /// text does not say clearly.
    public static func locale(of text: String, user: Locale) -> Locale {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let guesses = recognizer.languageHypotheses(withMaximum: hypotheses)
        guard let best = guesses.max(by: { $0.value < $1.value }) else { return user }

        let found = Locale(identifier: Locale.Language(identifier: best.key.rawValue).maximalIdentifier)
        // The same words can count as simplified and traditional Chinese, which together make the result clear.
        let confidence = guesses
            .filter { isSameLanguage(Locale(identifier: $0.key.rawValue), found) }
            .reduce(0) { $0 + $1.value }
        return confidence >= clearEnough && !isSameLanguage(found, user) ? found : user
    }

    /// The language to speak an answer in. Claude answers in the language of the question, so that one counts as long as the
    /// answer does not say clearly, for example when only its first words are here.
    public static func locale(ofAnswer text: String, to question: String, user: Locale) -> Locale {
        let found = locale(of: text, user: locale(of: question, user: user))
        return isSameLanguage(found, user) ? user : found
    }

    /// Whether these are plainly words of another language than all of those. A few words say too little, and names are in every language.
    public static func isForeign(_ text: String, to known: [Locale]) -> Bool {
        guard text.spokenWords.count >= fewWords else { return false }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let guesses = recognizer.languageHypotheses(withMaximum: hypotheses).map { (locale: Locale(identifier: $0.key.rawValue), share: $0.value) }
        let own = guesses.filter { guess in known.contains { isSameLanguage($0, guess.locale) } }.reduce(0) { $0 + $1.share }
        return (guesses.map(\.share).max() ?? 0) > likely && own < unlikely
    }
    private static let fewWords = 3, likely = 0.6, unlikely = 0.1

    /// Compares languages without region or script. Cantonese counts as Chinese, because macOS lists it both ways.
    public static func isSameLanguage(_ one: Locale, _ other: Locale) -> Bool {
        code(of: one) == code(of: other)
    }

    private static func code(of locale: Locale) -> String? {
        let code = locale.language.languageCode?.identifier
        return code == "yue" ? "zh" : code
    }
}
