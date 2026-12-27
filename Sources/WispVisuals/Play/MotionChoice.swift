/// The one setting about movement.
public enum MotionSetting: String, CaseIterable, Sendable {
    /// What Claude marked to play plays once, and what it marked to offer gets a button.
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

/// What to do about movement on one stage.
public enum MotionChoice: Equatable, Sendable {
    case still
    /// The quiet button. Without steps they are fetched when it is pressed.
    case offer(needsSteps: Bool)
    /// Once, by itself, along with the voice.
    case play

    /// - Parameters:
    ///   - isAnswering: Whether the steps came with the answer that is being given. Nothing starts by itself later.
    ///   - reducesMotion: Then the steps are shown as still pictures, and only when they are asked for.
    public init(_ reel: Reel, setting: MotionSetting, isAnswering: Bool, reducesMotion: Bool, hasPlayed: Bool = false) {
        let hasSteps = reel.length > 0
        guard setting != .never, reel.stage.mark != .still || hasSteps else {
            self = .still
            return
        }
        let mayPlay = setting == .automatic && reel.stage.mark == .play && reel.stage.hasNewSteps && isAnswering && !reducesMotion && !hasPlayed
        self = mayPlay && hasSteps ? .play : .offer(needsSteps: !hasSteps)
    }
}

/// Short questions about the movement itself, which need no answer from Claude when the steps are there already.
public enum MotionRequest: Equatable, Sendable {
    case play, stop, video

    private static let longest = 6
    private static let plays: Set<String> = [
        "animate", "animate it", "animate this", "animate that", "play", "play it", "play it again", "play the animation", "open the animation",
        "open animation", "show the animation", "show me the animation", "show it moving", "make it move", "replay", "replay it", "again", "once more",
    ]
    private static let stops: Set<String> = ["stop", "stop it", "stop the animation", "pause", "pause it", "freeze"]
    private static let videos: Set<String> = ["make a video", "make it a video", "make a video of it", "make a video of this", "save it as a video", "save a video"]
    private static let politeness: Set<String> = ["please", "can", "could", "you", "now", "ok", "okay", "hey", "wisp"]

    /// Nil for every other question, and for anything longer: "animate how a determinant changes" is for Claude.
    public init?(_ question: String) {
        let words = question.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !Self.politeness.contains($0) }
        guard !words.isEmpty, words.count <= Self.longest else { return nil }
        let text = words.joined(separator: " ")
        if Self.plays.contains(text) { self = .play } else if Self.stops.contains(text) { self = .stop } else if Self.videos.contains(text) { self = .video } else { return nil }
    }
}
