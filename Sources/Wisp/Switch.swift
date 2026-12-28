import Foundation

/// The switches in the panel, from top to bottom.
enum Switch: String, CaseIterable {
    case sounds
    case speakAnswers
    case captions
    case drawings
    case boards = "keepBoards"
    case hintsFirst
    case askBeforeRisky
    case watchTasks
    case headStart

    var title: String {
        switch self {
        case .sounds: "Sounds"
        case .speakAnswers: "Speak answers"
        case .captions: "Captions"
        case .drawings: "Draw while talking"
        case .boards: "Keep my boards"
        case .hintsFirst: "Hints first"
        case .askBeforeRisky: "Ask before risky steps"
        case .watchTasks: "Watch the screen during tasks"
        case .headStart: "Head start"
        }
    }

    /// What it is until the user chose. A new switch has to say so here.
    var isOnAtFirst: Bool {
        switch self {
        case .sounds, .speakAnswers, .captions, .drawings, .boards, .askBeforeRisky, .watchTasks, .headStart: true
        case .hintsFirst: false
        }
    }

    func isOn(in defaults: UserDefaults) -> Bool { defaults.object(forKey: rawValue) as? Bool ?? isOnAtFirst }
}
