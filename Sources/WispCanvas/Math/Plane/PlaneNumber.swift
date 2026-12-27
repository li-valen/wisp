/// An entry of a matrix or of a vector, as exact as it was written: a whole number, a decimal or a fraction such as 1/2.
public struct PlaneNumber: Hashable, Sendable {
    /// In lowest terms, with the sign above the line.
    let top: Int
    let bottom: Int
    /// What is worked out from a decimal may be rounded, and what comes from other numbers never is.
    let isDecimal: Bool

    static let largest = 20
    /// Digits behind the point that are kept.
    private static let places = 6
    private static let mostDigits = 12
    private static let largestBottom = 9_999

    /// Nil for anything else, and for what is not between -20 and 20.
    public init?(_ word: String) {
        let isNegative = word.first == "-"
        let digits = isNegative || word.first == "+" ? word.dropFirst() : word[...]
        guard let size = Self.fraction(digits) ?? Self.decimal(digits), size.top <= Self.largest * size.bottom else { return nil }
        self.init(isNegative ? -size.top : size.top, size.bottom, isDecimal: digits.contains("."))
    }

    init(_ top: Int, _ bottom: Int = 1, isDecimal: Bool = false) {
        let common = max(commonDivisor(top, bottom), 1)
        self.top = top / common
        self.bottom = bottom / common
        self.isDecimal = isDecimal && bottom != common
    }

    var value: Double { Double(top) / Double(bottom) }

    private static func whole(_ digits: Substring) -> Int? {
        guard !digits.isEmpty, digits.count <= mostDigits, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(digits)
    }

    private static func fraction(_ word: Substring) -> (top: Int, bottom: Int)? {
        let parts = word.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let top = whole(parts[0]), let bottom = whole(parts[1]), (1 ... largestBottom).contains(bottom),
              top <= largest * bottom else { return nil }
        return (top, bottom)
    }

    private static func decimal(_ word: Substring) -> (top: Int, bottom: Int)? {
        let parts = word.split(separator: ".", omittingEmptySubsequences: false)
        guard let first = parts.first, parts.count <= 2, let before = parts.count == 2 && first.isEmpty ? 0 : whole(first), before <= largest else {
            return nil
        }
        guard parts.count == 2 else { return (before, 1) }
        guard whole(parts[1]) != nil else { return nil }
        let bottom = power(places)
        let behind = (0 ... places).reduce(0) { sum, place in sum * 10 + (digit(parts[1], at: place) ?? 0) }
        return (before * bottom + (behind + 5) / 10, bottom)  // one digit more than is kept, to round with
    }

    private static func digit(_ digits: Substring, at place: Int) -> Int? { digits.dropFirst(place).first?.wholeNumberValue }
    private static func power(_ places: Int) -> Int { (0 ..< places).reduce(1) { power, _ in power * 10 } }

    // MARK: As text

    /// As it stands on a draw line.
    public var text: String {
        if bottom == 1 { return String(top) }
        return isDecimal ? Self.decimalText(top, bottom, places: Self.places) ?? "\(top)/\(bottom)" : "\(top)/\(bottom)"
    }

    var latex: String { isDecimal || bottom == 1 ? text : (top < 0 ? "-" : "") + #"\frac{\#(abs(top))}{\#(bottom)}"# }

    /// For the paper, in one row. A decimal keeps at most three places.
    var row: String {
        guard isDecimal, Self.decimalText(top, bottom, places: Self.shownPlaces) == nil else { return text }
        let power = Self.power(Self.shownPlaces)
        return Self.decimalText(Int((value * Double(power)).rounded()), power, places: Self.shownPlaces) ?? text
    }

    /// Whether `row` leaves out digits.
    var isShortened: Bool { row != text }

    private static let shownPlaces = 3

    /// All digits of a decimal that ends within so many places, or nil for any other.
    static func decimalText(_ top: Int, _ bottom: Int, places: Int) -> String? {
        let power = power(places)
        guard power.isMultiple(of: bottom), case let (digits, isTooLarge) = abs(top).multipliedReportingOverflow(by: power / bottom), !isTooLarge else {
            return nil
        }
        let behind = String(String(digits % power + power).dropFirst())  // with its leading zeros
        let kept = String(behind.reversed().drop { $0 == "0" }.reversed())
        return (top < 0 ? "-" : "") + String(digits / power) + (kept.isEmpty ? "" : "." + kept)
    }
}

/// The greatest whole number that divides both. 0 for two zeros.
func commonDivisor(_ a: Int, _ b: Int) -> Int {
    var (a, b) = (a.magnitude, b.magnitude)
    while b != 0 { (a, b) = (b, a % b) }
    return Int(clamping: a)
}
