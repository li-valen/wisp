/// Everything on a stage at one moment of its play, ready to be drawn.
public struct StageFrame: Equatable, Sendable {
    /// In the order they are drawn in.
    public let figures: [Figure]
    /// The words of the step that runs, or "".
    public let caption: String

    public func figure(_ id: String) -> Figure? { figures.first { $0.id == id } }
}

/// A thing at one moment.
public struct Figure: Equatable, Sendable, Identifiable {
    public let id: String
    public let form: StageForm
    /// Where a linear map on the board found it. The still picture shows both, or nobody could tell what the map did.
    public let before: StageForm?
    public let label: String
    public let tint: Tint
    public let isDashed: Bool
    public let isFaint: Bool
    /// On the second plot, if the board has one.
    public let isBelow: Bool
    /// The part of its length that the pen has drawn.
    public let reach: Double
    /// From 0, not there yet, to 1.
    public let presence: Double
    /// How much is done of the matrices that carry it. 1 for everything else.
    public let arrival: Double
    /// For a number, the decimals it is written with.
    public let decimals: Int
}

/// Something that Claude wrote and that cannot be drawn. For Claude, with the next question.
public struct StageProblem: Equatable, Sendable {
    /// The thing, or the step as text.
    public let id: String
    public let reason: String
}
