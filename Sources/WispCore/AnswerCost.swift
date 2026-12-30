import Foundation

/// What an answer took, for the line under it.
public struct AnswerCost: Equatable, Sendable {
    /// One for each time that Claude looked at the screen.
    public let looks: [TokenCount]
    /// The model that answered because the chosen one was too busy.
    public let standIn: ClaudeModel?

    public init(looks: [TokenCount], standIn: ClaudeModel? = nil) { (self.looks, self.standIn) = (looks, standIn) }

    public var tokens: TokenCount { looks.dropFirst().reduce(looks.first ?? TokenCount(), +) }

    /// "3 looks, 21,000 tokens". Nil if there is nothing to say, because nothing was counted.
    public func words(in locale: Locale = .current) -> String? {
        let sentences = [standIn.map { "\($0.shortName) answered." }, counts(in: locale)].compactMap { $0 }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// The exact numbers, for whoever rests the pointer on the line.
    public func details(in locale: Locale = .current) -> String? {
        let tokens = tokens
        guard tokens.total > 0 else { return nil }
        func shown(_ count: Int) -> String { count.formatted(.number.locale(locale)) }
        let kept = tokens.kept > 0 ? ", \(shown(tokens.kept)) of them kept from before" : ""
        return "Read \(shown(tokens.read)) tokens\(kept). Wrote \(tokens.isWhole ? "" : "at least ")\(shown(tokens.written))."
    }

    private func counts(in locale: Locale) -> String? {
        let total = tokens.total
        guard total > 0 else { return nil }
        let price = tokens.credits.map { ", \($0.formatted(.number.precision(.significantDigits(1...2)).locale(locale))) credits" } ?? ""
        return "\(looks.count) look\(looks.count == 1 ? "" : "s"), \(Self.rounded(total).formatted(.number.locale(locale))) tokens" + price
    }

    private static func rounded(_ count: Int) -> Int {
        let step = switch count {
        case ..<10: 1
        case ..<1_000: 10
        case ..<10_000: 100
        default: 1_000
        }
        return (count + step / 2) / step * step
    }
}

extension ClaudeModel {
    /// Without the name that Anthropic gave it: "Fast".
    public var shortName: String { String(displayName.prefix { $0 != "(" }).trimmingCharacters(in: .whitespaces) }
}
