/// The colors that everybody has a word for. Claude is only told of four inks, and calls things by these words all the same.
extension Tint {
    static let named: [Tint] = [.red, .orange, .yellow, .green, .blue, .indigo, .violet, .purple, .pink, .brown, .black, .gray, .white]

    /// The paper's own.
    static let inks = turns + [.ink]

    /// The color that somebody writes this word for: one of the four inks, or one of these.
    static func called(_ word: String) -> Tint? { word == "grey" ? .gray : Tint(rawValue: word) }

    /// The color that a label gives to its thing: "red", "red light", "violet (400 nm)". Nil when the word is only a part of a name, as in "red-black tree", "green function" or
    /// "black hole". Nobody can know all of those, so the other words are the ones that are allowed. Two colors are none.
    static func named(in label: String) -> Tint? {
        let words = label.lowercased().split { !$0.isLetter && !$0.isNumber && !"-'\u{2019}".contains($0) }.map(String.init)
        let colors = words.compactMap(called).filter(named.contains)
        guard let color = colors.first, colors.count == 1 else { return nil }
        let others = words.filter { called($0) != color }
        return others.allSatisfy { harmless.contains($0) || $0.first?.isNumber == true } ? color : nil
    }

    /// Shades, light, units, and what is drawn or is only there to have a color.
    private static let harmless: Set<String> = [
        "light", "dark", "deep", "bright", "pale", "the", "a", "one", "is", "more", "less", "most", "least",
        "color", "colour", "colored", "coloured", "paint", "ink", "ray", "rays", "beam", "beams", "wave", "waves", "wavelength", "wavelengths", "photon", "photons", "laser", "band",
        "nm", "thz", "degrees", "line", "arrow", "dot", "dots", "point", "curve", "circle", "square", "triangle", "area", "ball", "balls", "marble", "marbles",
    ]
}
