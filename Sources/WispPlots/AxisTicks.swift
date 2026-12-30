import CoreGraphics
import Foundation
import WispCanvas

/// The numbers along one axis: round ones, as many as can be read at a glance, or parts of pi where the range is made of them.
///
/// They depend on the range and its length alone, so nothing that is drawn later can change them.
struct AxisTicks {
    struct Tick {
        let value: Double
        let text: String
        let words: InkWords
    }

    private enum Room {
        /// Points from one number to the next, at least.
        static let across: CGFloat = 56, up: CGFloat = 42
        /// Between two numbers next to each other.
        static let gap: CGFloat = 16
        static let mostTries = 12
    }

    let range: ClosedRange<Double>
    let ticks: [Tick]

    /// `asked` is what the board was made for, if more than that can be seen.
    init(_ range: ClosedRange<Double>, length: CGFloat, isUpright: Bool, asked: ClosedRange<Double>? = nil) {
        self.range = range
        let size = max(range.upperBound - range.lowerBound, 1e-12)
        let least = size / Double(max(length, 1)) * Double(isUpright ? Room.up : Room.across)
        let isInPi = Self.isInPi(asked ?? range)
        let steps = isInPi ? TickStep.parts(ofPiFrom: least, over: size) : TickStep.round(from: least)
        var found: [Tick] = []
        for step in steps.prefix(Room.mostTries) {
            found = Self.ticks(range, step, size)
            // Long numbers need more room than short ones.
            guard !isUpright, found.count > 1, let widest = found.map(\.words.size.width).max() else { break }
            if step.size / size * Double(length) >= Double(widest + Room.gap) { break }
        }
        ticks = found
    }

    private static func ticks(_ range: ClosedRange<Double>, _ step: TickStep, _ size: Double) -> [Tick] {
        let slack = size * 1e-9
        let first = ((range.lowerBound - slack) / step.size).rounded(.up), last = ((range.upperBound + slack) / step.size).rounded(.down)
        guard last >= first else { return [] }
        let most = max(abs(first), abs(last)) * step.size
        return stride(from: first, through: last, by: 1).map { count in
            let text = step.text(count, most: most)
            return Tick(value: step.value(count), text: text, words: InkWords(text, .tick))
        }
    }

    /// Whether an end of the range was written with pi, also when it was rounded: `2pi`, `6.28`. No other number that anybody writes is that close.
    private static func isInPi(_ range: ClosedRange<Double>) -> Bool {
        [range.lowerBound, range.upperBound].contains { end in
            // Far out every number is close to a quarter of pi, and there is no step for that many.
            guard end != 0, abs(end) <= 1000 * .pi, end != end.rounded() else { return false }
            let halves = (end / (.pi / 2)).rounded(), quarters = (end / (.pi / 4)).rounded()
            let isRounded = halves != 0 && abs(halves) <= 8 && abs(end - halves * .pi / 2) < 0.004
            return isRounded || (quarters != 0 && abs(end - quarters * .pi / 4) < 1e-9 * max(1, abs(end)))
        }
    }
}

/// The way from one number to the next: 1, 2 or 5 times a power of ten, or a part of pi.
struct TickStep {
    private let digit: Int
    private let power: Int
    /// For a step in pi: its size is `digit / quarters` of pi.
    private let quarters: Int?

    var size: Double {
        if let quarters { return Double(digit) * .pi / Double(quarters) }
        return power < 0 ? Double(digit) / pow(10, Double(-power)) : Double(digit) * pow(10, Double(power))
    }

    /// Dividing by a power of ten gives the same number as writing it, which adding up tenths does not.
    func value(_ count: Double) -> Double {
        if quarters != nil || power >= 0 { return count * size }
        return count * Double(digit) / pow(10, Double(-power))
    }

    static func round(from least: Double) -> [TickStep] {
        let start = Int(log10(max(least, 1e-12)).rounded(.down))
        return (start ... start + 4).flatMap { power in [1, 2, 5].map { TickStep(digit: $0, power: power, quarters: nil) } }.filter { $0.size >= least * 0.999 }
    }

    /// Quarters are only for a short range, because nobody reads `7pi/4` at a glance.
    static func parts(ofPiFrom least: Double, over size: Double) -> [TickStep] {
        let whole = [1, 2, 5, 10, 20, 50, 100, 200, 500].map { TickStep(digit: $0, power: 0, quarters: 1) }
        let steps = (size < 1.1 * .pi ? [4, 2] : [2]).map { TickStep(digit: 1, power: 0, quarters: $0) } + whole
        let fitting = steps.filter { $0.size >= least * 0.999 }
        return fitting.isEmpty ? steps.suffix(1) : fitting
    }

    // MARK: - As text

    private static let largestPlain = 1e6, smallestPlain = 1e-3
    /// With four digits there is no comma, or a year would get one.
    private static let leastGrouped = 1e4

    /// `most` is the largest number on the axis.
    func text(_ count: Double, most: Double) -> String {
        if count == 0 { return "0" }
        if let quarters { return inPi(Int(count) * digit, over: quarters) }
        let isLarge = most >= Self.largestPlain && size >= most * 1e-3
        let isSmall = most < Self.smallestPlain * 10 && size < Self.smallestPlain
        return isLarge || isSmall ? withPower(Int(count) * digit) : plain(value(count), isGrouped: most >= Self.leastGrouped)
    }

    private func plain(_ value: Double, isGrouped: Bool) -> String {
        let style = FloatingPointFormatStyle<Double>.number.locale(Locale(identifier: "en_US"))
            .grouping(isGrouped ? .automatic : .never).precision(.fractionLength(0 ... max(0, -power)))
        return abs(value).formatted(style).withMinus(value < 0)
    }

    /// `2·10⁻⁵`, and `10⁶` for one of them.
    private func withPower(_ units: Int) -> String {
        let digits = String(abs(units)), body = digits.reversed().drop { $0 == "0" }.reversed().map(String.init)
        let exponent = power + digits.count - 1
        let front = body[0] + (body.count > 1 ? "." + body.dropFirst().joined() : "")
        return "$" + (units < 0 ? "-" : "") + (front == "1" ? "" : front + "\\cdot ") + "10^{\(exponent)}$"
    }

    private func inPi(_ count: Int, over quarters: Int) -> String {
        let shared = Self.divisor(abs(count), quarters)
        let (top, bottom) = (abs(count) / shared, quarters / shared)
        return "$" + (count < 0 ? "-" : "") + (top == 1 ? "" : "\(top)") + "\\pi" + (bottom == 1 ? "" : "/\(bottom)") + "$"
    }

    private static func divisor(_ first: Int, _ second: Int) -> Int { second == 0 ? max(first, 1) : divisor(second, first % second) }
}

private extension String {
    /// With the sign that is as wide as a plus.
    func withMinus(_ isNegative: Bool) -> String { isNegative ? "\u{2212}" + self : self }
}
