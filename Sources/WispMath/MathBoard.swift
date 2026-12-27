import CoreGraphics

/// One `@math` line.
public struct MathLine: Equatable, Sendable, Identifiable {
    /// Its number on the board, counted from 1, which is what `@focus` names.
    public let id: String
    public let latex: String
    /// A short reason in plain words, which may have math between dollar signs. Empty for none.
    public let note: String
}

/// The lines of a `@board math`. Immutable: each command gives the next board.
public struct MathBoard: Equatable, Sendable {
    public static let maxLines = 30

    public let title: String
    public let lines: [MathLine]
    /// The last id sent with `@focus`. It may be unknown.
    public let focusedID: String?

    public init(title: String = "") { self.init(title: title, numbered: [], focusedID: nil) }

    /// A whole board at once. Lines past `maxLines` are left out.
    public init(title: String, lines: [(latex: String, note: String)], focusedID: String? = nil) {
        let numbered = zip(1..., lines.prefix(Self.maxLines)).map { MathLine(id: "\($0)", latex: $1.latex, note: $1.note) }
        self.init(title: title, numbered: numbered, focusedID: focusedID)
    }

    private init(title: String, numbered lines: [MathLine], focusedID: String?) {
        self.title = title
        self.lines = lines
        self.focusedID = focusedID
    }

    public func adding(_ latex: String, note: String = "") -> MathBoard {
        guard lines.count < Self.maxLines else { return self }
        let line = MathLine(id: "\(lines.count + 1)", latex: latex, note: note)
        // A new line is where the voice goes next, so it takes the emphasis back.
        return MathBoard(title: title, numbered: lines + [line], focusedID: nil)
    }

    public func focusing(_ id: String) -> MathBoard { MathBoard(title: title, numbered: lines, focusedID: id) }

    /// What VoiceOver says for the whole board.
    public var spokenSummary: String {
        let spoken = lines.map { PlainMath.text($0.latex) + ($0.note.isEmpty ? "" : ", " + MathText.spoken($0.note)) }
        return ([title.isEmpty ? "Math" : MathText.spoken(title)] + spoken).joined(separator: ". ")
    }
}
