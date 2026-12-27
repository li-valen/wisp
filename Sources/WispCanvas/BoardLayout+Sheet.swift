import CoreGraphics

/// The sheet of paper around a board, cut to what is on it.
public extension LaidOutBoard {
    /// True when the smallest type on the board is still about 13 points, which a 13 inch laptop can show.
    var isReadable: Bool { scale >= BoardLayout.readableScale - 0.001 }

    /// The board while it streams in. Nothing is scaled and everything keeps its distance to the top left corner, so
    /// the sheet grows to the right and down and nodes stay where they are.
    func growing(titleWidth: CGFloat = 0) -> LaidOutBoard {
        onSheet(growth: 1, titleWidth: titleWidth, isCentered: false)
    }

    /// The board when it has stopped growing, with everything where it was. Only lines that were still guesses go.
    func finished(titleWidth: CGFloat = 0) -> LaidOutBoard {
        onSheet(growth: 1, titleWidth: titleWidth, isCentered: false, keepsGuesses: false)
    }

    /// The board when it has stopped growing: as large as its sheet allows, on a sheet that is then cut down to it.
    ///
    /// `titleWidth` is how wide the title is when it is drawn, so that the sheet keeps room for it.
    func settled(scaledUpTo limit: CGFloat = 1.2, titleWidth: CGFloat = 0) -> LaidOutBoard {
        let page = Page(size: size, title: title?.text ?? "")
        guard contentBounds.width > 0, contentBounds.height > 0 else { return self }
        let room = min(page.area.width / contentBounds.width, page.area.height / contentBounds.height)
        return onSheet(growth: max(1, min(limit / scale, room)), titleWidth: titleWidth, isCentered: true)
    }

    private func onSheet(growth: CGFloat, titleWidth: CGFloat, isCentered: Bool, keepsGuesses: Bool? = nil) -> LaidOutBoard {
        let page = Page(size: size, title: title?.text ?? "")
        let margin = Page.margin(for: size)
        let content = CGSize(width: contentBounds.width * growth, height: contentBounds.height * growth)
        guard content.width > 0, content.height > 0 else { return self }
        let sheet = CGSize(
            width: min(size.width, (max(content.width, titleWidth) + margin * 2).rounded(.up)),
            height: min(size.height, (page.area.minY + content.height + margin).rounded(.up))
        )
        let left = isCentered ? (sheet.width - content.width) / 2 : margin
        let move = Placement(
            scale: growth, x: left - contentBounds.minX * growth, y: page.area.minY - contentBounds.minY * growth
        )
        let label = title.map { Label(text: $0.text, frame: CGRect(origin: $0.frame.origin, size: CGSize(
            width: sheet.width - margin * 2, height: $0.frame.height
        ))) }
        return LaidOutBoard(
            kind: kind, size: sheet, scale: scale * growth, title: label,
            drawing: drawing(edges: keepsGuesses ?? !isCentered ? edges : edges.filter { !$0.isExpected }).placed(by: move), focusedID: focusedID
        )
    }

    private func drawing(edges: [Edge]) -> Drawing {
        Drawing(
            nodes: nodes, edges: edges, groups: groups, timeline: timeline, columns: columns, bars: bars, plot: plot
        )
    }
}

public extension BoardLayout {
    /// A layout in the first size at which the board can be read: the preferred one, then wider, then all of `room`.
    ///
    /// `room` is what the screen can spare, such as 1360 by 760 points on a 13 inch MacBook. Only a board that is too
    /// much even for that is shrunk below `readableScale`.
    static func layout(_ board: Board, preferring size: CGSize, upTo room: CGSize, measure: Measure) -> LaidOutBoard {
        let most = CGSize(width: max(size.width, room.width), height: max(size.height, room.height))
        let sizes = [
            size, CGSize(width: (size.width + most.width) / 2, height: size.height), CGSize(width: most.width, height: size.height), most,
        ]
        var best: LaidOutBoard?
        for size in sizes {
            let next = layout(board, in: size, measure: measure)
            if next.isReadable { return next }
            if next.scale > (best?.scale ?? 0) * 1.02 { best = next }
        }
        return best ?? layout(board, in: size, measure: measure)
    }

    /// Lays out with normal nodes, and again with compact ones when the first drawing is too large to be read.
    internal static func readable(in area: CGSize, _ draw: (_ isCompact: Bool) -> Drawing) -> Drawing {
        let normal = draw(false)
        guard fit(normal, in: area) < readableScale else { return normal }
        let compact = draw(true)
        return fit(compact, in: area) > fit(normal, in: area) ? compact : normal
    }

    /// The scale at which a drawing fills the area.
    internal static func fit(_ drawing: Drawing, in area: CGSize) -> CGFloat {
        min(area.width / max(drawing.bounds.width, 1), area.height / max(drawing.bounds.height, 1))
    }
}
