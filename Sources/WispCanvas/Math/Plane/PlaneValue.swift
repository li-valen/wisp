import Foundation

/// A number that Wisp worked out, as it is written on the paper.
struct PlaneValue: Hashable, Sendable {
    let value: Double
    let latex: String
    /// The same in one row for a label on the plane, such as "1/2".
    let row: String
    /// True when digits were left out.
    let isRounded: Bool

    /// What stands to the right of its name: "= 5", or "\approx 0.71" for one that is rounded.
    var claim: String { (isRounded ? #"\approx "# : "= ") + latex }

    private init(value: Double, latex: String, row: String? = nil, isRounded: Bool = false) {
        self.value = value
        self.latex = latex
        self.row = row ?? latex
        self.isRounded = isRounded
    }

    /// `top / bottom`, where `bottom` is positive. With `isDecimal` it is not written as a fraction.
    init(_ top: Int, over bottom: Int, isDecimal: Bool) {
        let number = PlaneNumber(top, bottom, isDecimal: isDecimal)
        let ending = PlaneNumber.decimalText(number.top, number.bottom, places: Self.exactPlaces)
        if isDecimal, ending == nil { self.init(rounding: number.value); return }
        self.init(value: number.value, latex: isDecimal ? ending ?? number.latex : number.latex, row: isDecimal ? ending : number.text)
    }

    /// Any number, to two places behind the point, or to two digits when it is small.
    init(rounding value: Double) { self.init(value: value, latex: Self.short(value), isRounded: true) }

    /// Several in one line, such as "2,\ 3".
    init(listing values: [PlaneValue]) {
        self.init(value: values.first?.value ?? 0, latex: values.map(\.latex).joined(separator: #",\ "#), isRounded: values.contains(where: \.isRounded))
    }

    /// Without its sign.
    var size: PlaneValue { PlaneValue(value: abs(value), latex: Self.unsigned(latex), row: Self.unsigned(row), isRounded: isRounded) }
    private static func unsigned(_ text: String) -> String { text.hasPrefix("-") ? String(text.dropFirst()) : text }

    func twice() -> PlaneValue { PlaneValue(value: value, latex: latex + #"\text{, twice}"#, isRounded: isRounded) }

    // MARK: Roots

    /// `(whole + sign * part * \sqrt{root}) / under`. The root is imaginary when `isImaginary`, and its `value` is then only
    /// the real part.
    struct Root {
        let whole: Int
        let part: Int
        let root: Int
        let under: Int
        var isImaginary = false
    }

    enum Sign: String { case plus = "+", minus = "-", both = #"\pm "# }

    init(_ number: Root, _ sign: Sign) {
        let common = max(commonDivisor(commonDivisor(number.whole, number.part), number.under), 1)
        let (whole, part, under) = (number.whole / common, number.part / common, number.under / common)
        let factor = (part == 1 && (number.root > 1 || number.isImaginary) ? "" : String(part)) + (number.isImaginary ? "i" : "")
        let root = factor + (number.root > 1 ? #"\sqrt{\#(number.root)}"# : "")
        // Without a whole part the sign goes in front of the fraction, and a plus is left out.
        let lead = sign == .plus ? "" : sign.rawValue.trimmingCharacters(in: .whitespaces)
        let spaced = sign == .minus ? "-" : lead + (lead.isEmpty || under > 1 ? "" : " ")
        let latex = switch (whole == 0, under == 1) {
        case (true, true): spaced + root
        case (true, false): lead + #"\frac{\#(root)}{\#(under)}"#
        case (false, true): "\(whole) \(sign.rawValue.trimmingCharacters(in: .whitespaces)) \(root)"
        case (false, false): #"\frac{\#(whole) \#(sign.rawValue.trimmingCharacters(in: .whitespaces)) \#(root)}{\#(under)}"#
        }
        let swing = number.isImaginary || sign == .both ? 0 : Double(part) * Double(number.root).squareRoot() * (sign == .minus ? -1 : 1)
        self.init(value: (Double(whole) + swing) / Double(under), latex: latex)
    }

    /// Two complex numbers as decimals, such as "0.6 \pm 0.8i".
    init(real: PlaneValue, imaginary: PlaneValue) {
        let turn = (imaginary.latex == "1" ? "" : imaginary.latex) + "i"
        self.init(
            value: real.value, latex: real.latex == "0" ? #"\pm "# + turn : real.latex + #" \pm "# + turn,
            isRounded: real.isRounded || imaginary.isRounded
        )
    }

    // MARK: Rounding

    /// A decimal with more digits than this is rounded.
    private static let exactPlaces = 3
    private static let roundedPlaces = 2
    /// Below this, two places would leave a single digit or none.
    private static let small = 0.1

    private static func short(_ value: Double) -> String {
        guard value.isFinite, value != 0 else { return "0" }
        let extra = abs(value) < small ? Int((-log10(abs(value))).rounded(.down)) : 0
        let power = pow(10, Double(roundedPlaces + min(extra, 9)))
        let rounded = (value * power).rounded() / power
        let text = String(format: "%.\(roundedPlaces + min(extra, 9))f", rounded)
        let kept = String(text.reversed().drop { $0 == "0" }.reversed())
        let whole = kept.hasSuffix(".") ? String(kept.dropLast()) : kept
        return whole == "-0" ? "0" : whole
    }
}
