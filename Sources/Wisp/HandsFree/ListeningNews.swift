import Combine
import Foundation

/// What the slip says while Wisp listens without a key: whether the microphone is open, and what goes on.
struct ListeningNews: Equatable {
    enum Stage: Equatable {
        /// The microphone is not on yet. With a wireless headset that takes a second.
        case opening
        case listening, thinking, working
        /// Whether somebody who talks over it is heard.
        case talking(isHeard: Bool)
    }

    let stage: Stage
    /// What was understood so far of what they say now. Never a guess about noise.
    var words = ""

    /// Sound comes from it. Nothing else makes the sign for it colorful.
    var isMicrophoneOpen: Bool { stage != .opening && stage != .talking(isHeard: false) }

    var line: String {
        if !words.isEmpty { return words }
        switch stage {
        case .opening: return "One moment…"
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .working: return "Working, and listening"
        case .talking(isHeard: true): return "Talk, and I'll stop"
        case .talking(isHeard: false): return "Microphone off"
        }
    }
}

/// What the slip shows. There is a slip for exactly as long as there is news.
@MainActor
final class ListeningBoard: ObservableObject {
    @Published private(set) var news: ListeningNews?
    /// How loud it is, from 0 to 1, while the microphone is open.
    @Published private(set) var level = 0.0
    var onEnd: () -> Void = {}

    func show(_ news: ListeningNews?) {
        if news != self.news { self.news = news }
        if news?.isMicrophoneOpen != true { hears(0) }
    }

    func hears(_ level: Double) {
        let level = news?.isMicrophoneOpen == true ? level : 0
        if level != self.level { self.level = level }
    }
}
