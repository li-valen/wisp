import WispCanvas

/// How the colors that things are called by look on Wisp's warm paper: a little earthy, like the four inks. There is only light paper.
///
/// Words have at least 4.5:1 on the paper, also on their own wash, and lines at least 3:1. A yellow that dark is brown, so lines have a shade of their own.
struct NamedInk: Equatable {
    /// For washes, dots and drawings, and for words.
    let marker: CanvasTheme.Marker
    let line: InkColor

    private init(_ tint: UInt32, line: UInt32, words: UInt32) {
        (marker, self.line) = (CanvasTheme.Marker(tint: InkColor(tint), ink: InkColor(words)), InkColor(line))
    }

    /// Nil for the paper's own inks.
    init?(_ tint: Tint) {
        switch tint {
        case .coral, .sage, .lilac, .apricot, .ink: return nil
        case .red: self.init(0xE2474C, line: 0xC62430, words: 0xA31D2A)
        case .orange: self.init(0xFF9433, line: 0xD0610A, words: 0x954400)
        case .yellow: self.init(0xFFD23F, line: 0xA98200, words: 0x735600)
        case .green: self.init(0x63B76C, line: 0x2F8A3E, words: 0x23662F)
        case .blue: self.init(0x6FA8F0, line: 0x2468C2, words: 0x1D529C)
        case .indigo: self.init(0x8C8CE0, line: 0x4440A6, words: 0x3B3791)
        case .violet: self.init(0xB07BE8, line: 0x7B3FC4, words: 0x6A33AC)
        case .purple: self.init(0xB565C4, line: 0x9A3AA0, words: 0x7A2F88)
        case .pink: self.init(0xF790B8, line: 0xD6457F, words: 0x9E2759)
        case .brown: self.init(0xB98862, line: 0x7E4E2A, words: 0x6B4022)
        case .black: self.init(0x4A4149, line: 0x1F1A1E, words: 0x1F1A1E)
        case .gray: self.init(0xA9A1A8, line: 0x7A7279, words: 0x5F575E)
        case .white: self.init(0xFFFFFF, line: 0x8F868C, words: 0x655C62)
        }
    }
}
