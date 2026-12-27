import CoreGraphics

// Only for the engine as it is in canvas-ink. The polished one in canvas-final has all of this itself, so leave this file
// out there. Everything else in Math/ is written for the polished engine and goes there unchanged.

extension InkStage {
    init(source: Source, theme: CanvasTheme, size _: CGSize, progress: Double?) {
        self.init(source: source, theme: theme, progress: progress)
    }
}

public extension LaidOutBoard {
    /// This engine keeps one sheet for the whole stream.
    func growing() -> LaidOutBoard { self }
}

public extension BoardLayout {
    /// This engine shrinks a board that does not fit and never asks for more room.
    static func layout(_ board: Board, preferring size: CGSize, upTo _: CGSize) -> LaidOutBoard { layout(board, in: size) }
}
