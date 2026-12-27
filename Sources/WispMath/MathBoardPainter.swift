import CoreGraphics

/// Paints one moment of a math board, in a context whose y axis points down. A plain function of its input: any thread.
struct MathBoardPainter {
    let theme: MathTheme
    let scene: MathBoardScene
    let cg: CGContext

    private var board: LaidOutMathBoard { scene.board }

    func paint() {
        fill(CGRect(origin: .zero, size: board.size), theme.paper)
        if let notes = board.notes { fill(notes, theme.notes) }
        if let title = board.title {
            entering(CGRect(x: 0, y: 0, width: board.size.width, height: title.frame.maxY + 8), scene.title) { draw(title, theme.ink) }
        }
        for row in board.rows { paint(row) }
    }

    private func paint(_ row: LaidOutMathBoard.Row) {
        let (strength, progress) = (scene.emphasis[row.id] ?? 0, scene.progress(of: row.id))
        if strength < 1 || progress < 1 {
            let quiet = scene.quiet * (1 - strength)
            entering(row.frame, progress) { paint(row, quiet: quiet) }
        }
        guard strength > 0 else { return }
        // The coral that the voice carries from line to line. On a new line it leads, and the math follows.
        covering(row.frame, strength) {
            fill(row.frame, theme.accent)
            entering(row.frame, progress) { paint(row, theme.onAccent, note: theme.onAccent) }
        }
    }

    private func paint(_ row: LaidOutMathBoard.Row, quiet: CGFloat) {
        guard quiet > 0 else { return paint(row, theme.ink, note: noteInk) }
        let words = CGRect(x: row.frame.minX, y: row.frame.minY, width: board.notes?.minX ?? row.frame.width, height: row.frame.height)
        faded(words, 1 - (1 - MathTheme.quietStrength) * quiet) { paintMath(row, theme.ink) }
        faded(row.frame, 1 - (1 - (board.notes == nil ? MathTheme.quietStrength : MathTheme.quietNoteStrength)) * quiet) { paintNote(row, noteInk) }
    }

    private func paint(_ row: LaidOutMathBoard.Row, _ ink: MathTint, note: MathTint) {
        paintMath(row, ink)
        paintNote(row, note)
    }

    /// Notes under their lines stand on the paper.
    private var noteInk: MathTint { board.notes == nil ? theme.ink : theme.noteInk }

    private func paintMath(_ row: LaidOutMathBoard.Row, _ ink: MathTint) {
        for formula in row.formulas {
            cg.saveGState()
            cg.translateBy(x: formula.origin.x, y: formula.origin.y)
            cg.scaleBy(x: formula.em, y: -formula.em)
            formula.layout.draw(in: cg, ink, weight: MathRenderer.standardWeight)
            cg.restoreGState()
        }
        if let words = row.words { draw(words, ink) }
    }

    private func paintNote(_ row: LaidOutMathBoard.Row, _ ink: MathTint) {
        if let note = row.note { draw(note, ink) }
    }

    private func draw(_ words: LaidOutMathBoard.Words, _ ink: MathTint) {
        cg.saveGState()
        cg.translateBy(x: words.corner.x, y: words.corner.y)
        cg.scaleBy(x: words.scale, y: words.scale)
        words.block.draw(in: cg, at: .zero, ink)
        cg.restoreGState()
    }

    private func fill(_ rect: CGRect, _ tint: MathTint) {
        cg.setFillColor(tint.cgColor)
        cg.fill(rect)
    }

    // MARK: Motion

    /// Opens from the left, the way a line is read, or fades in when motion is reduced.
    private func entering(_ frame: CGRect, _ part: CGFloat, _ body: () -> Void) {
        scene.isReduced ? faded(frame, part, body) : wiped(frame, MathEase.inOut(part), body)
    }

    private func covering(_ frame: CGRect, _ part: CGFloat, _ body: () -> Void) {
        scene.isReduced ? faded(frame, part, body) : wiped(frame, part, body)
    }

    private func wiped(_ frame: CGRect, _ part: CGFloat, _ body: () -> Void) {
        guard part > 0 else { return }
        guard part < 1 else { return body() }
        cg.saveGState()
        cg.clip(to: CGRect(x: frame.minX, y: frame.minY, width: frame.width * part, height: frame.height))
        body()
        cg.restoreGState()
    }

    private func faded(_ frame: CGRect, _ part: CGFloat, _ body: () -> Void) {
        guard part > 0 else { return }
        guard part < 1 else { return body() }
        cg.saveGState()
        cg.clip(to: frame)
        cg.setAlpha(part)
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        body()
        cg.endTransparencyLayer()
        cg.restoreGState()
    }
}
