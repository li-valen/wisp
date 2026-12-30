import Foundation

/// The switches in the panel.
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
    case lookAlong
    case updates = "lookForUpdates"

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
        case .lookAlong: "Look along during a guide"
        case .headStart: "Head start"
        case .updates: "Update notice"
        }
    }

    /// Where its line is. Only what changes with the situation is always in sight, the rest is under More with what it belongs to.
    enum Place { case everyday, hearing, talking, keeping, tasks }

    var place: Place {
        switch self {
        case .speakAnswers, .hintsFirst: .everyday
        case .sounds, .captions: .hearing
        case .drawings: .talking
        case .boards, .updates: .keeping
        case .askBeforeRisky, .watchTasks, .lookAlong, .headStart: .tasks
        }
    }

    static func at(_ place: Place) -> [Switch] { allCases.filter { $0.place == place } }

    /// What it is until the user chose. A new switch has to say so here.
    var isOnAtFirst: Bool {
        switch self {
        case .sounds, .speakAnswers, .captions, .drawings, .boards, .askBeforeRisky, .watchTasks, .lookAlong, .headStart, .updates: true
        case .hintsFirst: false
        }
    }

    func isOn(in defaults: UserDefaults) -> Bool { defaults.object(forKey: rawValue) as? Bool ?? isOnAtFirst }
}
