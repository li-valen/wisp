import WispCanvas

/// The board that a reply has drawn so far, whichever kind it is: a sheet of the engine's, or a stage. Immutable.
///
///     visual = splitter.feed(chunk).reduce(visual) { $0.applying($1) }
///     if let stage = visual.stage, stage.view != nil { show(stage) } else { show(SheetLayout.layout(visual.sheet, …)) }
public struct LiveVisual: Equatable, Sendable {
    /// Everything that Wisp can draw without a stage: nodes, charts, lines of math, diagrams, text, and its own plane.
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

    public var title: String { stage?.title ?? sheet.title }

    /// The board at the start of the next answer, which may change it.
    public func expectingAnswer() -> LiveVisual { LiveVisual(sheet: sheet, stage: stage?.expectingAnswer()) }

    /// The end of the answer. A picture that nobody said a word about gets its frame now.
    public func finished() -> LiveVisual { with(stage: stage?.framed()) }

    /// Whether a line belongs on the board that is open. One that does not needs a board of its own beside it, or nobody would ever see it.
    public func takes(_ piece: VisualPiece) -> Bool {
        switch piece {
        case .speech, .unread, .note, .stage(.board), .math(.board): return true
        case let .draw(command):
            switch command {
            case .board, .clear, .focus, .axis: return true
            default: return command.screen != nil || stage == nil
            }
        case .math: return stage == nil
        case .stage(.put): return stage != nil || sheet.isBare
        case .stage: return true
        }
    }

    public func applying(_ piece: VisualPiece) -> LiveVisual {
        switch piece {
        case let .speech(text):
            let said = said.after(text)
            // Words after the picture mean that it is complete, so it can have its frame.
            return LiveVisual(sheet, said == self.said ? stage : stage?.framed(), said, unread)
        case .note: return self
        case let .unread(line, reason): return adding(Unread(line: line, reason: reason))
        case let .stage(command) where takes(piece): return applying(command)
        case let .draw(command) where takes(piece): return applying(command)
        case let .math(command) where takes(piece):
            if case .board = command { return starting(LiveBoard().applying(command)) }
            return LiveVisual(sheet.applying(command), stage, said, unread)
        case .stage: return adding(Self.homeless)
        case .draw, .math: return adding(Unread(line: "a line for another kind of board", reason: "a stage takes @put, @move, @focus and @axis"))
        }
    }

    private static let homeless = Unread(line: "a line for a stage", reason: "the open board is no stage")

    // MARK: - Commands

    private func applying(_ command: DrawCommand) -> LiveVisual {
        // Marks belong to whoever draws on the screens, also kinds of them that come later.
        guard command.screen == nil else { return self }
        switch command {
        case .board, .clear: return starting(LiveBoard().applying(command))
        case let .focus(id) where stage != nil: return with(stage: stage?.framed().applying(.focus(id: id), said: said))
        case let .axis(x, y) where stage != nil: return with(stage: stage?.applying(.axes(x: x, y: y)))
        default: return LiveVisual(sheet.applying(command), stage, said, unread)
        }
    }

    private func applying(_ command: StageCommand) -> LiveVisual {
        switch command {
        case .board: return LiveVisual(LiveBoard(), Stage(kind: .sketch).applying(command), said, unread)
        case .put: return LiveVisual(LiveBoard(), (stage ?? begun).applying(command, said: said), said, unread)
        // Wisp's plane moves by itself, so a step for it has nothing left to do.
        case .remove, .step, .focus, .axes: return stage == nil && sheet.math.kind != .plane ? adding(Self.homeless) : with(stage: stage?.applying(command, said: said))
        }
    }

    /// The stage that a first `@put` begins without a board line of its own. Under the title of an empty plane it is squared paper with the
    /// vectors that were meant for that plane, and everywhere else blank paper is the safe guess.
    private var begun: Stage {
        guard sheet.math.kind == .plane else { return Stage(kind: .sketch, title: sheet.title) }
        let vectors = sheet.math.drawLines.enumerated().compactMap { StageLine.arrow(for: $1, number: $0) }
        return vectors.reduce(Stage(kind: .grid, title: sheet.title)) { $0.applying(.put($1)) }
    }

    private func starting(_ sheet: LiveBoard) -> LiveVisual { LiveVisual(sheet, nil, said, unread) }
    private func with(stage: Stage?) -> LiveVisual { LiveVisual(sheet, stage, said, unread) }
    private func adding(_ line: Unread) -> LiveVisual { LiveVisual(sheet, stage, said, unread + [line]) }
}
