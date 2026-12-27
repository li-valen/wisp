/// A picture of a screen made so small that nothing can be read in it. Two of them tell whether the screen changed by itself,
/// such as a page that finished loading, which leaves no other trace.
///
/// A blinking cursor or the minute of the clock does not count, and neither does any other change smaller than about a word.
public struct ScreenSketch: Equatable, Sendable {
    /// The longer edge. In a picture of 1600 pixels a cell is 8 pixels wide.
    public static let edge = 192
    static let bytesPerCell = 4
    /// How much one color of a cell may differ, of 255, and how many cells may differ by more.
    static let tolerance = 16
    static let cellsAllowed = 8

    private let width: Int
    /// Red, green, blue and a byte that is not used, for each cell.
    private let cells: [UInt8]

    /// Nil if there are not as many bytes as cells of that width would have.
    public init?(width: Int, cells: [UInt8]) {
        guard width > 0, !cells.isEmpty, cells.count.isMultiple(of: width * Self.bytesPerCell) else { return nil }
        self.width = width
        self.cells = cells
    }

    public func isLike(_ other: ScreenSketch) -> Bool {
        guard width == other.width, cells.count == other.cells.count else { return false }
        var different = 0
        for start in stride(from: 0, to: cells.count, by: Self.bytesPerCell) {
            let isDifferent = (start..<start + 3).contains { abs(Int(cells[$0]) - Int(other.cells[$0])) > Self.tolerance }
            different += isDifferent ? 1 : 0
            if different > Self.cellsAllowed { return false }
        }
        return true
    }
}
