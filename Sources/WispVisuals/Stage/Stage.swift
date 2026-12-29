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
    /// How often the picture has been complete, which is when the next words come. Names and numbers wait for that, so that all of a round are placed
    /// together and none has to move because of a line that comes after it.
    private(set) var round = 0
    /// In which of them each thing arrived.
    private var rounds: [String: Int] = [:]
    /// Whether something on it has a shape that everybody knows, so that one step up is as long as one across. Settled with the frame, once and for all.
    public private(set) var hasTrueUnits = false
    /// Whether the paper shows its axes, numbers and dots: a plot only does once something measured has come to it, or its axes have names. It keeps them from then on. They have
    /// their place all the time, so nothing makes room when they come.
    public private(set) var hasAxes: Bool
    /// The steps belong to an earlier answer, and the next one starts a new list.
    private var hasOldSteps = false

    public struct Focus: Equatable, Sendable {
        public let id: String
        public let cue: VoicePlace
    }

    public init(kind: StageKind, title: String = "", view: StageView? = nil, mark: MotionMark = .still, across: ClosedRange<Double>? = nil) {
        (self.kind, self.title, self.view, self.mark, self.across) = (kind, title, view, mark, across)
        hasAxes = kind != .plot
    }

    /// What came with the first words has the number 0, what came after them the next one, and so on.
    public func round(of id: String) -> Int { rounds[id] ?? 0 }

    /// Whether everything on it has its name, so that nothing is left to come but the next line.
    public var isComplete: Bool { view != nil && !things.contains { round(of: $0.id) >= round } }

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
        case let .remove(id): next.remove(known(id))
        case let .step(step): next.add(step.renaming(known), said)
        case let .focus(id): next.focus = Array((next.focus + [Focus(id: known(id), cue: said)]).suffix(StageLimits.steps))
        case let .axes(x, y): (next.xName, next.yName, next.hasAxes) = (x, y, hasAxes || !(x + y).isEmpty)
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

    /// The same stage once its picture is complete: with a view, which it keeps from then on, and with the names of all that is there.
    public func framed() -> Stage {
        guard !isComplete, !things.isEmpty else { return self }
        return trueToShape().showing(view ?? Reel(self).fittingView())
    }

    /// Whether what comes before the first words can still change its units. Nobody should see that.
    public var isFrameOpen: Bool {
        guard round == 0, kind == .plot, let view, view.below == nil else { return false }
        let paper = StageRoom.paper(for: kind), rooms = [true, false].map { StageRoom(with(trueUnits: $0), view: view, paper: paper) }
        return rooms[0].scale != rooms[1].scale
    }

    private func trueToShape() -> Stage { round == 0 ? with(trueUnits: things.contains(where: \.shape.isGeometry)) : self }

    private func with(trueUnits: Bool) -> Stage {
        var next = self
        next.hasTrueUnits = trueUnits
        return next
    }

    public func showing(_ view: StageView) -> Stage {
        var next = self
        (next.view, next.round) = (view, round + 1)
        return next
    }

    /// With the steps of a later answer, which cannot change anything else. For steps that are fetched when they are needed.
    public func taking(stepsFrom commands: [StageCommand]) -> Stage {
        commands.reduce(expectingAnswer()) { stage, command in
            guard case .step = command else { return stage }
            return stage.applying(command)
        }
    }

    /// The name of a thing that was called like something in formulas, such as a text called x.
    static func aside(_ id: String) -> String { id + "_" }
    private func known(_ id: String) -> String { things.contains { $0.id == id } || !things.contains { $0.id == Self.aside(id) } ? id : Self.aside(id) }

    // MARK: - Changes

    private mutating func put(_ thing: Thing) {
        let known = things.first { $0.id == thing.id }
        guard known != nil || things.count < StageLimits.things else { return }
        var thing = thing
        thing.tint = wanted(by: thing) ?? known.flatMap { $0.shape.takesTint == thing.shape.takesTint && $0.look.tint == nil ? $0.tint : nil } ?? freeTint(for: thing)
        things = known == nil ? things + [thing] : things.map { $0.id == thing.id ? thing : $0 }
        rounds[thing.id] = round
        hasAxes = hasAxes || thing.isMeasured
        if thing.look.tint == thing.tint, thing.shape.takesTint { giveWay(to: thing) }
    }

    /// The color that it asks for. If a thing that words were said about got that by itself, Claude does not know of it, and two curves that are
    /// compared would look like one. Nothing on the board changes then, and the new one gets another color.
    private func wanted(by thing: Thing) -> Tint? {
        guard let tint = thing.look.tint, thing.shape.takesTint else { return thing.look.tint }
        let isTaken = things.contains { $0.id != thing.id && $0.look.tint == nil && $0.shape.takesTint && $0.tint == tint && self.round(of: $0.id) < round }
        return isTaken ? nil : tint
    }

    /// A color that something only got because nobody asked for one belongs to whoever asks for it by name, or two curves look like one. Once words
    /// were said about the picture, nothing on it changes its color any more.
    private mutating func giveWay(to thing: Thing) {
        for other in things where other.id != thing.id && other.look.tint == nil && other.shape.takesTint && other.tint == thing.tint && round(of: other.id) == round {
            var changed = other
            changed.tint = freeTint(for: other)
            things = things.map { $0.id == other.id ? changed : $0 }
        }
    }

    /// The marker that is used least, so that the first few things differ. After that it is shared with something faint or dashed, if there is any.
    private func freeTint(for thing: Thing) -> Tint {
        guard thing.shape.takesTint else { return .ink }
        func use(_ tint: Tint) -> Int { things.filter { $0.tint == tint }.reduce(0) { $0 + ($1.look.isFaint || $1.look.isDashed ? 1 : 2) } }
        return Tint.turns.min { use($0) < use($1) } ?? .coral
    }

    private mutating func remove(_ id: String) {
        things = things.filter { $0.id != id }
        rounds[id] = nil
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

    /// Two that say the same can still look different, while the names of one of them are not placed yet.
    public func looksLike(_ other: Stage) -> Bool { self == other && round == other.round && rounds == other.rounds && hasTrueUnits == other.hasTrueUnits && hasAxes == other.hasAxes }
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
