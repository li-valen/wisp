import WispCanvas
import WispVisuals

/// What of a board comes with which words. Claude writes an answer in two seconds and saying it takes half a minute, so all of a board is here, and laid
/// out, long before most of it is talked about.
struct BoardTelling: Equatable {
    private struct Cut: Equatable {
        /// How much of the answer comes before it, in letters and digits.
        var place: Int
        /// The board with this line on it, and with all before.
        var board: LiveBoard
        /// Wisp's plane moves with these words.
        var isMoving: Bool
    }

    /// The board as it was before this answer.
    private let known: LiveBoard
    /// A new one is there with the first things on it, also if it opens before their words.
    private let isNew: Bool
    private var cuts: [Cut] = []

    init(after known: LiveBoard, isNew: Bool) { (self.known, self.isNew) = (known, isNew) }

    mutating func adds(_ board: LiveBoard, at place: Int, isMoving: Bool) {
        let isSame = cuts.last?.place == place
        let cut = Cut(place: place, board: board, isMoving: isMoving || isSame && cuts.last?.isMoving == true)
        cuts = (isSame ? cuts.dropLast() : cuts) + [cut]
    }

    /// No more words come. What was drawn after the last ones belongs to these.
    mutating func ends(at place: Int, lastWordsFrom start: Int) {
        guard let last = cuts.last, last.place == place, start < place else { return }
        cuts.removeLast()
        adds(last.board, at: max(start, cuts.last?.place ?? start), isMoving: last.isMoving)
    }

    /// Where the first thing on it comes.
    var start: Int { cuts.first { $0.board.hasContent }?.place ?? .max }

    /// What can be seen of it when the voice is here. The highlight is always that of the words.
    func seen(at heard: Int) -> LiveBoard {
        func board(at place: Int) -> LiveBoard { cuts.last { $0.place <= place }?.board ?? known }
        return board(at: isNew ? max(heard, start) : heard).focused(like: board(at: heard))
    }

    func isWhole(at heard: Int) -> Bool { cuts.allSatisfy { $0.place <= heard } }

    /// Whether the plane on it moves with the words between these two places.
    func moves(after old: Int, upTo heard: Int) -> Bool { cuts.contains { $0.isMoving && $0.place > old && $0.place <= heard } }

    /// Whether it has done that before: with earlier words, or in an earlier answer with the same matrix and vectors.
    func isAgain(after old: Int) -> Bool {
        cuts.contains { $0.isMoving && $0.place <= old } || known.math.plane.matrix != nil && known.math.plane == cuts.last?.board.math.plane
    }
}

/// A picture as it is once these words come, with everything that was put on it before.
struct PictureRound: Equatable {
    let place: Int
    let board: LiveVisual
}

/// A board that cannot be seen yet, or cannot be seen yet as this answer changes it.
struct ComingBoard: Equatable {
    let id: OpenBoard.ID
    var board: LiveVisual
    var continues: OpenBoard.ID?
    var lostLines = 0
    let isNew: Bool
    /// How much of the answer comes before it.
    private(set) var place: Int

    func at(_ place: Int) -> ComingBoard {
        var next = self
        next.place = place
        return next
    }
}
