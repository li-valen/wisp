import CoreGraphics

public extension BoardPart {
    /// Something on a stage. Whoever circles one of the `middles`, or goes around the frame, means it. `words` say what it is.
    init(thing id: String, _ words: String, frame: CGRect, middles: [CGPoint]) {
        self.init(kind: .figure, id: id, text: LabelVoice.unmarked(words), frame: frame, middles: middles)
    }
}
