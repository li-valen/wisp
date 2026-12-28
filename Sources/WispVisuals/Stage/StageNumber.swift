import Foundation

/// How numbers are written on a stage and in its text.
public enum StageNumber {
    /// Names that count. A number called one of these, and written as a whole number, stays whole while it runs, and so do the sums and
    /// bars made with it.
    static let counters: Set<String> = ["i", "j", "k", "m", "n", "N"]
    private static let mostDecimals = 4
    static let usualDecimals = 2
    /// A number below this would lose all that is in it with the usual decimals. It gets two digits that count, unless it is tiny.
    private static let small = 0.01, digitsOfSmall = 2, mostForSmall = 8

    static func isCounter(_ thing: Thing, _ steps: [Step]) -> Bool {
        guard counters.contains(thing.id), case let .formula(formula, _) = thing.shape else { return false }
        let starts = steps.compactMap { step -> Formula? in
            guard case let .run(id, from) = step.motion, id == thing.id else { return nil }
            return from
        }
        return ([formula] + starts).allSatisfy { $0.constant.map { $0 == $0.rounded() } ?? false }
    }

    /// As short as it can be without being another number.
    public static func short(_ value: Double) -> String {
        let text = value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.significantDigits(1 ... 12)))
        return text == "-0" ? "0" : text
    }

    /// The decimals that a number needs to be written in full, or two when it would need too many, and more only for a small one.
    static func decimals(for value: Double) -> Int {
        guard value.isFinite else { return 0 }
        let exact = (0 ... mostDecimals).first { isExact(value, decimals: $0) }
        guard exact == nil, abs(value) < small else { return exact ?? usualDecimals }
        return min(mostForSmall, Int(-log10(abs(value))) + digitsOfSmall)
    }

    /// Whether it is written in full with so many decimals. Otherwise it is only about that much.
    static func isExact(_ value: Double, decimals: Int) -> Bool {
        let power = pow(10, Double(decimals))
        return abs((value * power).rounded() / power - value) < 1e-9 * max(1, abs(value))
    }

    /// With a real minus sign, and never "-0.00".
    public static func text(_ value: Double, decimals: Int) -> String {
        guard value.isFinite else { return "none" }
        let text = String(format: "%.\(decimals)f", value)
        guard text.hasPrefix("-") else { return text }
        return text.contains { $0 != "-" && $0 != "0" && $0 != "." } ? "\u{2212}" + text.dropFirst() : String(text.dropFirst())
    }
}
