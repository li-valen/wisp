import CoreGraphics
import Foundation

/// Rounding and writing of the numbers on a chart.
enum ChartNumber {
    private static let steps: [Double] = [1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]
    /// Beyond this, differences between values would overflow.
    private static let largest = 1e100

    static func limited(_ value: Double) -> Double {
        value.isFinite ? max(-largest, min(largest, value)) : 0
    }

    /// The next round number that is at least `value`. Zero for zero.
    static func ceiling(_ value: Double) -> Double {
        guard value > 1e-100 else { return 0 }
        let power = magnitude(value)
        return (steps.first { $0 * power >= value * 0.999_999 } ?? 10) * power
    }

    /// The power of ten at or below a positive value.
    static func magnitude(_ value: Double) -> Double { pow(10, log10(value).rounded(.down)) }

    static func floorLog10(_ value: Double) -> Int { Int(log10(value).rounded(.down)) }

    /// As short as it can be: "1,240", "3.5", "2.4M".
    static func text(_ value: Double, decimals: Int = 2) -> String {
        let size = abs(value)
        guard size < 1e15 else { return "\(value)" }
        for (limit, unit) in [(1e12, "T"), (1e9, "B"), (1e6, "M")] where size >= limit {
            return plain(value / limit, decimals: 2) + unit
        }
        let isTiny = size > 0 && size < 0.01 && decimals <= 2
        return isTiny ? "\(value)" : plain(value, decimals: decimals)
    }

    /// The numbers of one series. All of a unit get as many decimals as the longest of them, so "12" is "12.0" next to "9.9".
    static func series(_ values: [Double]) -> [String] {
        let texts = values.map { text($0) }
        let units = texts.map { String($0.reversed().prefix { !$0.isNumber }.reversed()) }
        let bodies = zip(texts, units).map { String($0.dropLast($1.count)) }
        let decimals = bodies.map { $0.split(separator: ".").dropFirst().first?.count ?? 0 }
        // Numbers that need more than usual are written out as they are.
        guard !texts.contains(where: { $0.contains("e") }), decimals.allSatisfy({ $0 <= 2 }) else { return texts }
        return bodies.indices.map { index in
            let most = zip(units, decimals).filter { $0.0 == units[index] }.map(\.1).max() ?? 0
            let zeros = String(repeating: "0", count: most - decimals[index])
            return bodies[index] + (decimals[index] == 0 && most > 0 ? "." : "") + zeros + units[index]
        }
    }

    /// Groups thousands and drops zeros at the end of the fraction.
    private static func plain(_ value: Double, decimals: Int) -> String {
        let factor = pow(10, Double(decimals))
        let units = Int((abs(value) * factor).rounded())
        let (whole, rest) = (units / Int(factor), units % Int(factor))
        let digits = Array(String(whole))
        let grouped = digits.indices.map { index in
            (index > 0 && (digits.count - index) % 3 == 0 ? "," : "") + String(digits[index])
        }.joined()
        let padded = String(repeating: "0", count: decimals - String(rest).count.clamped(to: decimals)) + String(rest)
        let fraction = rest == 0 ? "" : "." + padded.trimmingZeros
        return (value < 0 && units > 0 ? "-" : "") + grouped + fraction
    }
}

/// An axis with round ends and round ticks.
struct ChartScale {
    let ticks: [Double]
    private let step: Double

    init(_ values: [Double]) {
        let limited = values.map(ChartNumber.limited)
        let (low, high) = (limited.min() ?? 0, limited.max() ?? 1)
        // Zero is worth showing when it is near.
        let start = low > 0 && low < high * 0.4 ? 0 : low
        let end = high < 0 && high > low * 0.4 ? 0 : high
        let isFlat = end - start <= max(abs(start), abs(end), 1e-80) * 1e-9
        let margin = isFlat ? max(abs(end) * 0.1, 1) : 0
        let rough = (end - start + margin * 2) / 5
        let power = ChartNumber.magnitude(rough)
        step = ([1, 2, 5].first { $0 * power >= rough * 0.8 } ?? 10) * power
        // A dot never sits right on the edge, unless that is zero.
        let air = (end - start) * 0.03
        let (bottom, top) = (start == 0 ? 0 : start - margin - air, end == 0 ? 0 : end + margin + air)
        let (first, last) = ((bottom / step).rounded(.down), (top / step).rounded(.up))
        ticks = (0 ... max(1, min(12, Int(last - first)))).map { [step] in (first + Double($0)) * step }
    }

    /// How far along the axis a value is, from 0 to 1.
    func part(_ value: Double) -> Double {
        let (low, high) = (ticks[0], ticks[ticks.count - 1])
        return max(0, min(1, (ChartNumber.limited(value) - low) / (high - low)))
    }

    func text(_ tick: Double) -> String {
        let text = ChartNumber.text(tick, decimals: max(0, min(6, -ChartNumber.floorLog10(step))))
        // With four digits there is no comma, or a year would get one.
        return ticks.allSatisfy { abs($0) < 1e4 } ? text.replacingOccurrences(of: ",", with: "") : text
    }
}

private extension Int {
    func clamped(to limit: Int) -> Int { Swift.min(self, limit) }
}

private extension String {
    var trimmingZeros: String { String(reversed().drop { $0 == "0" }.reversed()) }
}
