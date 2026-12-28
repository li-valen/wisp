import WispCanvas

/// A movement by name. Each one says how something gets to where the finished picture has it, never where it goes from there. So
/// whatever Claude writes, a stage always ends on the picture that was there from the start.
public enum Motion: Equatable, Sendable {
    /// The pen draws it along its length.
    case trace([String])
    /// It comes in where it is.
    case show([String])
    /// Straight to its place, from here.
    case slide(String, from: Place)
    /// Into its place by so many degrees, counterclockwise. Several things turn as one, around `about` or their middle.
    case turn([String], degrees: Formula, about: Place?)
    /// Over the line through two places, as a sheet of paper is turned over.
    case flip([String], Place, Place)
    /// A number runs to its value, from this one, and everything made with it follows.
    case run(String, from: Formula)
    /// A linear map moves the grid and all that it carries, by the law of Wisp's own plane.
    case apply(String)
    /// It grows out of another shape or curve, which stays.
    case morph(String, from: String)

    /// The words that a movement begins with.
    static let names: Set<String> = ["trace", "show", "slide", "turn", "flip", "run", "apply", "morph"]

    /// The same with other names for the things on the board.
    func renaming(_ name: (String) -> String) -> Motion {
        switch self {
        case let .trace(ids): .trace(ids.map(name))
        case let .show(ids): .show(ids.map(name))
        case let .slide(id, from): .slide(name(id), from: from)
        case let .turn(ids, degrees, about): .turn(ids.map(name), degrees: degrees, about: about)
        case let .flip(ids, first, second): .flip(ids.map(name), first, second)
        case let .run(id, from): .run(name(id), from: from)
        case let .apply(id): .apply(name(id))
        case let .morph(id, from): .morph(name(id), from: name(from))
        }
    }

    /// The things that it moves.
    public var targets: [String] {
        switch self {
        case let .trace(ids), let .show(ids), let .turn(ids, _, _), let .flip(ids, _, _): return ids
        case let .slide(id, _), let .run(id, _), let .apply(id), let .morph(id, _): return [id]
        }
    }

    var seconds: Double {
        switch self {
        case .show: return 0.35
        case .slide: return 0.9
        case .trace, .turn, .flip, .morph: return 1.3
        case .run: return 1.8
        case .apply: return PlaneMotion.duration
        }
    }
}

public enum Pace: String, CaseIterable, Sendable {
    case slow, fast

    var factor: Double { self == .slow ? 1.7 : 0.55 }
}

/// One line of movement.
public struct Step: Equatable, Sendable {
    public private(set) var motion: Motion
    /// A few words under the picture while it runs, for when no voice explains it. "" for none.
    public let caption: String
    public let pace: Pace?
    /// It starts together with the step before it.
    public let isTogether: Bool
    /// The words that come before it in the answer. It waits until the voice has said them.
    public internal(set) var cue = VoicePlace.start

    public init(_ motion: Motion, caption: String = "", pace: Pace? = nil, isTogether: Bool = false) {
        (self.motion, self.caption, self.pace, self.isTogether) = (motion, caption, pace, isTogether)
    }

    var seconds: Double { motion.seconds * (pace?.factor ?? 1) }

    func renaming(_ name: (String) -> String) -> Step {
        var step = self
        step.motion = motion.renaming(name)
        return step
    }
}
