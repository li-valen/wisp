/// A board that has numbers on it, so that what is drawn there can move. Immutable: `applying` returns the next one.
///
/// It holds what Claude wrote. `Reel` works out where everything is.
public struct Stage: Equatable, Sendable {
    public let kind: StageKind
    public let title: String
    public let mark: MotionMark
    /// What the paper shows. Nil until it is known: then `framed()` sets it once, and it never changes again by itself.
    public private(set) var view: StageView?
    /// How far x has to go, when that is all that was said about the view.
    let across: ClosedRange<Double>?
    /// In the order of arrival, which is also the order they are drawn in.
    public private(set) var things: [Thing] = []
    public private(set) var steps: [Step] = []
    /// What the voice points at, and when.
    public private(set) var focus: [Focus] = []
    public private(set) var xName = ""
    public private(set) var yName = ""
    /// The steps belong to an earlier answer, and the next one starts a new list.
    private var hasOldSteps = false

    public struct Focus: Equatable, Sendable {
        public let id: String
        public let cue: VoicePlace
    }

    public init(kind: StageKind, title: String = "", view: StageView? = nil, mark: MotionMark = .still, across: ClosedRange<Double>? = nil) {
        (self.kind, self.title, self.view, self.mark, self.across) = (kind, title, view, mark, across)
    }

    /// What the voice points at when it is here.
    public func focused(at voice: VoicePlace) -> String? { focus.last { $0.cue <= voice }?.id }

    /// Whether its steps came with the answer that is being given.
    public var hasNewSteps: Bool { !steps.isEmpty && !hasOldSteps }

    /// `said` is how much of the answer comes before the line.
    public func applying(_ command: StageCommand, said: VoicePlace = .start) -> Stage {
        var next = self
        switch command {
        case let .board(kind, title, view, mark, across): return Stage(kind: kind, title: title, view: view, mark: mark, across: across)
        case let .put(thing): next.put(thing)
        case let .remove(id): next.remove(id)
        case let .step(step): next.add(step, said)
        case let .focus(id): next.focus = Array((next.focus + [Focus(id: id, cue: said)]).suffix(StageLimits.steps))
        case let .axes(x, y): (next.xName, next.yName) = (x, y)
        }
        return next
    }

    /// The same stage at the start of the next answer. What it holds stays, and new steps will replace the old ones.
    public func expectingAnswer() -> Stage {
        var next = self
        next.hasOldSteps = true
        next.focus = []
        // The words they waited for were said in an earlier answer.
        next.steps = steps.map { step in
            var step = step
            step.cue = .start
            return step
        }
        return next
    }

    /// The same stage with a view, once its picture is complete. One that has a view keeps it.
    public func framed() -> Stage {
        guard view == nil, !things.isEmpty else { return self }
        return showing(Reel(self).fittingView())
    }

    public func showing(_ view: StageView) -> Stage {
        var next = self
        next.view = view
        return next
    }

    /// With the steps of a later answer, which cannot change anything else. For steps that are fetched when they are needed.
    public func taking(stepsFrom commands: [StageCommand]) -> Stage {
        commands.reduce(expectingAnswer()) { stage, command in
            guard case .step = command else { return stage }
            return stage.applying(command)
        }
    }

    // MARK: - Changes

    private mutating func put(_ thing: Thing) {
        let known = things.first { $0.id == thing.id }
        guard known != nil || things.count < StageLimits.things else { return }
        var thing = thing
        thing.tint = thing.look.tint ?? known.flatMap { $0.shape.takesTint == thing.shape.takesTint && $0.look.tint == nil ? $0.tint : nil } ?? freeTint(for: thing)
        things = known == nil ? things + [thing] : things.map { $0.id == thing.id ? thing : $0 }
    }

    /// The marker that is used least, so that the first few things differ.
    private func freeTint(for thing: Thing) -> Tint {
        guard thing.shape.takesTint else { return .ink }
        let used = things.map(\.tint)
        func count(_ tint: Tint) -> Int { used.filter { $0 == tint }.count }
        return Tint.turns.min { count($0) < count($1) } ?? .coral
    }

    private mutating func remove(_ id: String) {
        things = things.filter { $0.id != id }
        steps = steps.filter { !$0.motion.targets.contains(id) }
        focus = focus.filter { $0.id != id }
    }

    private mutating func add(_ step: Step, _ said: VoicePlace) {
        let known = hasOldSteps ? [] : steps
        guard known.count < StageLimits.steps else { return }
        var step = step
        step.cue = said
        (steps, hasOldSteps) = (known + [step], false)
    }

    public static func == (left: Stage, right: Stage) -> Bool {
        left.kind == right.kind && left.title == right.title && left.mark == right.mark && left.view == right.view && left.things == right.things
            && left.steps == right.steps && left.focus == right.focus && left.xName == right.xName && left.yName == right.yName
    }
}

/// The boards that are stages. Raw values are the words of the stream, next to those of `BoardKind` and `MathBoardKind`.
public enum StageKind: String, CaseIterable, Sendable {
    /// Two axes with numbers. Across and up have scales of their own.
    case plot
    /// Squared paper around the origin, for vectors and what is made of them. A square is a square. What one matrix does to the plane is
    /// not a stage: that is Wisp's own board `plane`.
    case grid
    /// Blank paper for everything else. A circle is round.
    case sketch

    public var isTrueToScale: Bool { self != .plot }
}

/// What Claude thinks of moving this board. Raw values are the words of the stream, and no word means `still`.
public enum MotionMark: String, CaseIterable, Sendable {
    case still
    /// It would add something. A small button offers it.
    case offer
    /// The movement is the point. It plays once by itself.
    case play
}

/// What the paper shows, at least.
public struct StageView: Equatable, Sendable {
    public let x: ClosedRange<Double>, y: ClosedRange<Double>
    /// How far up and down a second plot goes that stands under the first and shares its x.
    public let below: ClosedRange<Double>?

    public init(x: ClosedRange<Double>, y: ClosedRange<Double>, below: ClosedRange<Double>? = nil) { (self.x, self.y, self.below) = (x, y, below) }
}

/// Caps that keep a runaway stream cheap, next to `CanvasLimits` and `MathLimits`.
public enum StageLimits {
    public static let things = 40
    public static let steps = 8
    public static let places = 40
    /// Seconds of movement in one play, however many steps there are.
    public static let seconds = 6.0
    /// Coordinates, and the ends of views. Beyond this, two neighbours on the paper would be the same number.
    public static let range = -1e12 ... 1e12
}
