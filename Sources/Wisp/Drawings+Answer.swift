import Foundation
import WispCanvas
import WispVisuals

/// What `Drawings` remembers while an answer arrives.
extension Drawings {
    enum Layout {
        /// How long marks stay after the voice is done.
        static let linger: Duration = .seconds(20)
        /// How much longer the marks of a proof check stay. Wisp cannot see what is typed, and that moves what they mark, too.
        static let thinkingTime: Duration = .seconds(280)
        /// So many always stay open. Beyond that the oldest one goes when no display has a free place for a new one.
        static let boardsThatStay = 3
        /// What the user asks about is around the pointer.
        static let pointerArea = CGSize(width: 140, height: 100)
        /// The companion and its aura beside the thing it points at.
        static let pointArea = CGSize(width: 106, height: 106)
    }

    /// What the user closed while the answer was on its way.
    enum Closed {
        /// The board that the question seemed to be about. Lines that change it go nowhere, but the answer can start another one.
        case subject
        /// A board of this answer, so the rest of the answer must not bring it back.
        case own
    }

    /// The answer that is arriving, or the last one.
    struct Answer {
        let id = UUID()
        var splitter = AnswerSplitter()
        /// False when the user turned drawing off, and once the answer was stopped.
        var isDrawing = false
        /// Whether its marks stay while the person thinks.
        var marksStay = false
        /// The app in front when it began, or nil while that is not known.
        var app: pid_t?
        /// What the marks are measured in. Dropped as soon as the answer is complete.
        var pictures: [CapturedScreen] = []
        var pointer = CGPoint.zero
        var pointedAt: [CGRect] = []
        var board = LiveVisual()
        /// All that it has said so far. A step of a stage waits for the words before it.
        var words = ""
        /// The open board that this answer draws on, or would change.
        var boardID: OpenBoard.ID?
        /// The board that it drew on last.
        var drawnID: OpenBoard.ID?
        /// The boards that belong to that one, see Drawings+Text.swift.
        var linked = Linked()
        /// That board if the user closed it. `board` still has all that it held, and gets the rest of the answer.
        var closedID: OpenBoard.ID?
        var closed: Closed?
        /// All boards as they were before this answer, for when it is taken back. Nil when there is no answer.
        var before: [OpenBoard]?
        /// Those of them that nobody could clear with drawing off, so they go when the answer begins.
        var unrelated: Set<OpenBoard.ID> = []
        /// The boards that the pointer was on when the question began.
        var underPointer: Set<OpenBoard.ID> = []
        /// More will be added later to what this answer draws, so its boards leave room for that.
        var isGrowing = false
        /// It reads something off a screen, so its board never takes the place of one that was read before.
        var isReading = false
        /// The boards that were there before a held rung goes on, and what it repeats of them.
        var kept: Set<OpenBoard.ID> = []
        var repeated = RepeatedLines(isLookedFor: false)
        /// What it drew or changed, as it is now, also if that has left the screen.
        var changed: [OpenBoard] = []
        var isRunning = false
        /// Words came after the last line that was drawn, so what is on the board is all of it.
        var hasGoneOn = false
        var hasPointed = false, hasDrawn = false, hasUnsettledBoard = false
        /// How many boards it started, and how many lines of math the last one lost.
        var newBoards = 0, lostLines = 0

        /// What `resume(isDrawing:)` needs to go on with it.
        var stopped: Answer {
            Answer(board: board, boardID: boardID, drawnID: drawnID, linked: linked, closedID: closedID, hasDrawn: hasDrawn, lostLines: lostLines)
        }
    }
}

extension VisualPiece {
    /// Whether it is said and not drawn. Nil for nothing but blanks.
    var isWords: Bool? {
        guard case let .speech(text) = self else { return false }
        return text.allSatisfy(\.isWhitespace) ? nil : true
    }

    /// The title of the board that this line starts, or nil for any other line.
    var newTitle: String? {
        switch self {
        case let .draw(.board(_, title)), let .math(.board(_, title)): return title
        case let .stage(.board(_, title, _, _, _)): return title
        case .speech, .draw, .math, .stage, .note, .unread: return nil
        }
    }
}
