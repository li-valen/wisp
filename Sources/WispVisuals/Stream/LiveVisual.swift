import WispCanvas

/// The board that a reply has drawn so far, whichever kind it is: a sheet of the engine's, or a stage. Immutable.
///
///     visual = splitter.feed(chunk).reduce(visual) { $0.applying($1) }
///     if let stage = visual.stage, stage.view != nil { show(stage) } else { show(SheetLayout.layout(visual.sheet, …)) }
public struct LiveVisual: Equatable, Sendable {
    /// Nodes, charts, lines of math and diagrams.
    public let sheet: LiveBoard
    /// Set while the open board is a stage.
    public let stage: Stage?
    /// How much of this answer has been handed out to speak. A step waits for the voice to get there.
    public let said: VoicePlace
    /// The lines of this answer that could not be read, for Claude.
    public let unread: [Unread]

    public struct Unread: Equatable, Sendable {
        public let line: String
        public let reason: String
    }

    public init(sheet: LiveBoard = LiveBoard(), stage: Stage? = nil) { self.init(sheet, stage, .start, []) }

    private init(_ sheet: LiveBoard, _ stage: Stage?, _ said: VoicePlace, _ unread: [Unread]) {
        (self.sheet, self.stage, self.said, self.unread) = (sheet, stage, said, unread)
    }

    /// The board at the start of the next answer, which may change it.
    public func expectingAnswer() -> LiveVisual { LiveVisual(sheet: sheet, stage: stage?.expectingAnswer()) }

    public func applying(_ piece: VisualPiece) -> LiveVisual {
        switch piece {
        case let .speech(text):
            let said = said.after(text)
            // Words after the picture mean that it is complete, so it can have its frame.
            return LiveVisual(sheet, said == self.said ? stage : stage?.framed(), said, unread)
        case let .draw(command): return applying(command)
        case let .math(command):
            if case .board = command { return with(sheet: LiveBoard().applying(command), stage: nil) }
            if stage != nil { return misplaced }
            return with(sheet: sheet.applying(command), stage: stage)
        case let .stage(command): return applying(command)
        case let .unread(line, reason): return LiveVisual(sheet, stage, said, unread + [Unread(line: line, reason: reason)])
        }
    }

    /// The end of the answer. A picture that nobody said a word about gets its frame now.
    public func finished() -> LiveVisual { with(sheet: sheet, stage: stage?.framed()) }

    private func applying(_ command: DrawCommand) -> LiveVisual {
        switch command {
        case .board, .clear: return with(sheet: LiveBoard().applying(command), stage: nil)
        case let .focus(id) where stage != nil: return with(sheet: sheet, stage: stage?.framed().applying(.focus(id: id), said: said))
        case let .axis(x, y) where stage != nil: return with(sheet: sheet, stage: stage?.applying(.axes(x: x, y: y)))
        case .point, .circle, .box, .arrow, .underline, .step: return self  // marks on a screen, for whoever shows those
        default: return stage == nil ? with(sheet: sheet.applying(command), stage: nil) : misplaced
        }
    }

    /// A line for another kind of board has no meaning here, and Claude should know that it did nothing.
    private var misplaced: LiveVisual {
        let line = Unread(line: "a line for another kind of board", reason: "a stage takes @put, @move, @focus and @axis")
        return LiveVisual(sheet, stage, said, unread + [line])
    }

    private func applying(_ command: StageCommand) -> LiveVisual {
        switch command {
        case .board: return with(sheet: LiveBoard(), stage: Stage(kind: .sketch).applying(command))
        // A stage is only opened by its board line. Without one there is no kind to go by, and blank paper is the safe guess.
        case .put: return with(sheet: sheet, stage: (stage ?? Stage(kind: .sketch)).applying(command, said: said))
        case .remove, .step, .focus, .axes: return with(sheet: sheet, stage: stage?.applying(command, said: said))
        }
    }

    private func with(sheet: LiveBoard, stage: Stage?) -> LiveVisual { LiveVisual(sheet, stage, said, unread) }
}
