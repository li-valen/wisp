import Foundation

/// The switches in the panel, from top to bottom.
enum Switch: String, CaseIterable {
    case sounds
    case drawings
    case boards = "keepBoards"
    case hintsFirst

    var title: String {
        switch self {
        case .sounds: "Sounds"
        case .drawings: "Draw while talking"
        case .boards: "Keep my boards"
        case .hintsFirst: "Hints first"
        }
    }

    /// What it is until the user chose. A new switch has to say so here.
    var isOnAtFirst: Bool {
        switch self {
        case .sounds, .drawings, .boards: true
        case .hintsFirst: false
        }
    }

    func isOn(in defaults: UserDefaults) -> Bool { defaults.object(forKey: rawValue) as? Bool ?? isOnAtFirst }
}
