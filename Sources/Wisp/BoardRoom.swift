import CoreGraphics
import WispCanvas
import WispVisuals

/// The sizes of sheet that a board is laid out for.
///
/// A board keeps the ones it opened with, also on another display and when it is changed much later. Otherwise the same board
/// would be arranged anew, on larger paper, although nothing on it lacked room.
struct BoardRoom: Equatable {
    /// Where everything should fit.
    let usual: CGSize
    /// What the sheet may grow to when it does not.
    let most: CGSize
    /// Whether lines of math leave room for longer ones that come later. This is settled when the board opens, too, or its reasons would
    /// move sideways with the next question.
    let isGrowing: Bool

    private static let largestUsual = CGSize(width: 900, height: 560)
    private static let narrowestUsual: CGFloat = 560
    /// The smallest paper. A single fact is two small nodes.
    static let least = CGSize(width: 260, height: 120)
    /// The part of a screen's width that a board starts out with. The rest shows what the user was looking at.
    private static let share: CGFloat = 0.45

    private init(usual: CGSize, most: CGSize, isGrowing: Bool) {
        (self.usual, self.most, self.isGrowing) = (usual, most, isGrowing)
    }

    /// For a new board on a display with this much room for its window.
    init(on display: CGSize, isGrowing: Bool = false) {
        let most = BoardCard.paper(in: display)
        self.init(usual: CGSize(
            width: min(max(display.width * Self.share, Self.narrowestUsual), Self.largestUsual.width, most.width),
            height: min(Self.largestUsual.height, most.height)
        ), most: most, isGrowing: isGrowing)
    }

    /// The same, or less on a display that is smaller than the one it opened on.
    func fitted(to display: CGSize) -> BoardRoom {
        let paper = BoardCard.paper(in: display)
        func smaller(_ size: CGSize) -> CGSize { CGSize(width: min(size.width, paper.width), height: min(size.height, paper.height)) }
        return BoardRoom(usual: smaller(usual), most: smaller(most), isGrowing: isGrowing)
    }

    /// The sheet that a new board opens with: enough for a usual one of its kind, so that it keeps its size while it fills.
    func paper(for board: LiveVisual) -> CGSize {
        let width = board.page == nil ? usual.width : min(usual.width, TextPageLayout.widest)
        return CGSize(width: width, height: min(Self.openingHeight(of: board), usual.height))
    }

    /// What a board that is all here begins with. A text keeps its width, or its lines would break anew with the first change.
    func least(for board: LiveVisual) -> CGSize { board.page == nil ? Self.least : CGSize(width: paper(for: board).width, height: Self.least.height) }

    /// The sheet for this much. One with text grows in a few large steps, or its edge would move with every line.
    func height(_ height: CGFloat, for board: LiveVisual) -> CGFloat {
        guard let page = board.page else { return height }
        return ([200, 330].filter { $0 >= TextPageLayout.openingHeight(of: page) } + [usual.height, most.height]).first { $0 >= height } ?? height
    }

    /// What a new board should have room for where it opens. A text may get as long as the screen, and its top should stay where it is.
    /// - Parameter whole: The size of a board that is all here. It may still be changed later, but nobody knows how.
    func reserve(for board: LiveVisual, whole: CGSize? = nil) -> CGSize {
        if let whole, !isGrowing { return whole }
        if let stage = board.stage { return StageRoom.paper(for: stage.kind) }
        return board.page == nil ? usual : CGSize(width: paper(for: board).width, height: most.height)
    }

    private static func openingHeight(of board: LiveVisual) -> CGFloat {
        if let page = board.page { return TextPageLayout.openingHeight(of: page) }
        guard !board.hasMath else { return 360 }
        switch board.ink.kind {
        case .timeline: return 400
        // A node of a flow comes before its line, and until then it can stand lower than in the end.
        case .flow, .tree, .compare: return 420
        case .chart: return 440
        case .cycle: return largestUsual.height  // even three things in a ring are this high
        }
    }
}
