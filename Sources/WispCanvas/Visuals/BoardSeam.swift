import CoreGraphics

public extension BoardPart {
    /// Something on a stage. Whoever circles one of the `middles`, or goes around the frame, means it. `words` say what it is, and `label` stands
    /// beside it. A line around it only goes around the `spot`, if there is one.
    init(thing id: String, _ words: String, called label: String, frame: CGRect, spot: CGRect? = nil, middles: [CGPoint]) {
        self.init(kind: .figure, id: id, text: LabelVoice.unmarked(words), frame: frame, middles: middles, label: LabelVoice.unmarked(label), spot: spot)
    }
}

public extension LiveBoard {
    /// Nothing is drawn on it yet but its title.
    var isBare: Bool {
        ink.nodes.isEmpty && ink.columns.isEmpty && ink.bars.isEmpty && ink.dots.isEmpty && math.lines.isEmpty && math.objects.isEmpty
            && math.plane.matrix == nil && math.page.isEmpty
    }
}
