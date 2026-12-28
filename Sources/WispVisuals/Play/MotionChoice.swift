import WispCanvas

/// The one setting about movement. It counts for Wisp's plane as well.
public enum MotionSetting: String, CaseIterable, Sendable {
    /// What is marked to play plays once, and what is marked to offer gets a button.
    case automatic
    case whenAsked
    case never

    /// The key in the defaults of the app.
    public static let key = "motion"

    public init(saved: String?) { self = saved.flatMap(MotionSetting.init) ?? .automatic }

    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .whenAsked: return "Only when I ask"
        case .never: return "Never"
        }
    }
}

/// How a board can move, as far as anybody has to know who decides about it.
public struct BoardMotion: Equatable, Sendable {
    public let mark: MotionMark
    /// Whether the way is known. If not, Claude can be asked for it.
    public let hasSteps: Bool
    /// Whether that came with the answer being given.
    public let isNew: Bool

    public init(mark: MotionMark, hasSteps: Bool, isNew: Bool) { (self.mark, self.hasSteps, self.isNew) = (mark, hasSteps, isNew) }

    public init(_ reel: Reel) { self.init(mark: reel.stage.mark, hasSteps: reel.length > 0, isNew: reel.stage.hasNewSteps) }

    /// Wisp's own plane. Its matrix is its step, and moving is what it is for.
    public static let plane = BoardMotion(mark: .play, hasSteps: true, isNew: true)

    /// Whether "play it again", the button and a click on the paper mean something here.
    public var isOffered: Bool { hasSteps || mark != .still }
}

/// What to do about the movement on one board. This is the only place that decides it.
public enum MotionChoice: Equatable, Sendable {
    case still
    /// The quiet button. Without steps they are fetched when it is pressed.
    case offer(needsSteps: Bool)
    /// Once, by itself, along with the voice if there is one.
    case play

    /// What has just happened to the board.
    public enum Occasion: Sendable {
        /// Its lines came with the answer that is being given.
        case arrived
        /// It came back from the shelf.
        case reopened
        /// Nothing: it has played, or its answer is over.
        case none
    }

    /// `reducesMotion` is the setting of macOS. The steps are then still pictures, and only when they are asked for.
    public init(_ motion: BoardMotion, _ occasion: Occasion, setting: MotionSetting, reducesMotion: Bool) {
        guard setting != .never, motion.isOffered else {
            self = .still
            return
        }
        let isDue = occasion == .reopened || occasion == .arrived && motion.isNew
        let mayPlay = setting == .automatic && motion.mark == .play && motion.hasSteps && isDue && !reducesMotion
        self = mayPlay ? .play : .offer(needsSteps: !motion.hasSteps)
    }
}

/// Short sentences about the movement itself, which need no answer from Claude when the steps are there.
///
/// "Play it again", "replay" and "once more" are not among them: the app has those already in `PlayAgain`, and no sentence belongs to two.
/// Both mean the same board, see VISUALS.md.
public enum MotionRequest: Equatable, Sendable {
    case play, stop, video
    /// Once more, at another speed.
    case slower, faster
    /// A video without the voice, and the end of one that is being made.
    case silentVideo, stopVideo

    private static let sentences: [String: MotionRequest] = Dictionary(uniqueKeysWithValues: [
        (["animate", "animate it", "animate this", "animate that", "play", "play it", "play this", "play that", "play the animation",
          "play the animation again", "open the animation", "open animation", "show the animation", "show me the animation", "show it moving",
          "show me it moving", "make it move", "let it move"], MotionRequest.play),
        (["stop the animation", "stop it", "stop moving", "pause", "pause it", "pause the animation", "freeze"], .stop),
        (["make a video", "make it a video", "make a video of it", "make a video of this", "make a video of that", "save it as a video", "save a video",
          "save this as a video", "save the video", "save a video of it", "save a video of this", "save a video of that"], .video),
        (["slower", "a bit slower", "a little slower", "play it slower", "play that slower", "show it slower", "show me that slower", "slow motion",
          "in slow motion", "play it in slow motion", "show it in slow motion"], .slower),
        (["faster", "a bit faster", "a little faster", "play it faster", "play that faster", "show it faster", "show me that faster"], .faster),
        (["make a silent video", "make a video without sound", "make a video without the voice", "make a silent video of this"], .silentVideo),
        (["stop the video", "cancel the video", "stop making the video"], .stopVideo),
    ].flatMap { texts, request in texts.map { ($0, request) } })
    private static let politeness: Set<String> = ["please", "can", "could", "you", "now", "ok", "okay", "hey", "wisp"]

    /// Nil for every other sentence, and for anything longer: "animate how a determinant changes" is for Claude.
    public init?(_ sentence: String) {
        guard let request = Self.sentences[Self.said(in: sentence)] else { return nil }
        self = request
    }

    /// Whether a sentence that is still being said is one of these, or can become one with more words.
    public static func mayBecome(_ soFar: String) -> Bool {
        let said = said(in: soFar)
        return sentences.keys.contains { $0.hasPrefix(said) }
    }

    private static func said(in sentence: String) -> String {
        sentence.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !politeness.contains($0) }.joined(separator: " ")
    }
}
