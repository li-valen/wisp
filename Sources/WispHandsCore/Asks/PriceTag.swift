// What counts as an amount of money comes from Freefall's safety/gate.py (MIT, see THIRD_PARTY.md).
import Foundation

/// The amount of money at the end of a name, such as "$4.99" or "Rent for 3,99 €".
struct PriceTag: Equatable {
    /// What stands in front of it.
    let before: String
    /// Prices to pay have them more often than prices to look at: "$120" may be a pin on a map.
    let hasCents: Bool
    /// "$9.99/month".
    let isRepeated: Bool

    /// Nil without one, and if it is nothing: "Start for $0".
    init?(endOf name: String) {
        guard name.utf8.contains(where: Self.digits.contains), name.count <= Self.longest,
              let found = Self.ending.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) else { return nil }
        let part = { (group: Int) in Range(found.range(at: group), in: name).map { String(name[$0]) } ?? "" }
        let amount = part(2)
        guard Self.isWorthSomething(amount) else { return nil }
        (before, isRepeated) = (part(1).trimmingCharacters(in: .whitespaces), !part(3).isEmpty)
        hasCents = amount.range(of: "[.,]\\d{2}(?!\\d)", options: .regularExpression) != nil
    }

    /// Whether the text names an amount anywhere.
    static func isNamed(in text: String) -> Bool {
        guard text.utf8.contains(where: digits.contains) else { return false }
        return anywhere.matches(in: text, range: NSRange(text.startIndex..., in: text)).contains { match in
            Range(match.range, in: text).map { isWorthSomething(String(text[$0])) } ?? false
        }
    }

    private static func isWorthSomething(_ amount: String) -> Bool { amount.contains { $0.isNumber && $0 != "0" } }

    // MARK: - The patterns

    private static let longest = 80
    private static let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
    private static let sign = "[\\p{Sc}]"
    private static let code = "(?:usd|eur|gbp|jpy|cny|rmb|inr|rub|chf|cad|aud|nzd|hkd|sgd|sek|nok|dkk|pln|brl|mxn|krw|dollars?|euros?)"
    private static let signBehind = "(?:\(sign)|\(code)\\b|kr\\b|zł|元|円|원)"
    /// "1,299.00", "1 299,00" and "49".
    private static let number = "(?:\\d{1,3}(?:[.,'’\\s]\\d{3})+(?:[.,]\\d{1,2})?|\\d+(?:[.,]\\d{1,2})?)(?![\\d])"
    private static let amount = "(?:(?:\\b(?:us|ca|au|nz|hk|sg|r)\\s?)?\(sign)\\s*\(number)|\\b\(code)\\s*\(number)|(?<![\\d.,])\(number)\\s*\(signBehind))"
    private static let period = """
    (?:/\\s*|\\b(?:per|a|an|each|every|pro|im|par|al|por|ao)\\s+|每)(?:mo|month|yr|year|wk|week|day|monat|jahr|woche|tag|mois|an|semaine|mes|año|ano|semana|月|年)\\b\\.?
    """
    private static let ending = pattern("^(.*?)(\(amount))\\s*(\(period))?[\\s*.!)\\]]*$")
    private static let anywhere = pattern(amount)

    private static func pattern(_ text: String) -> NSRegularExpression {
        do { return try NSRegularExpression(pattern: text, options: .caseInsensitive) } catch { preconditionFailure("Not a pattern: \(text)") }
    }
}
