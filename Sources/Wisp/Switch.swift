import Foundation

/// The switches in the panel.
enum Switch: String, CaseIterable {
    case sounds
    case drawings
    case hintsFirst

    var title: String {
        switch self {
        case .sounds: "Sounds"
        case .drawings: "Draw while talking"
        case .hintsFirst: "Hints first"
        }
    }

    /// What it is until the user chose.
    var isOnAtFirst: Bool {
        switch self {
        case .sounds, .drawings: true
        case .hintsFirst: false
        }
    }

    func isOn(in defaults: UserDefaults) -> Bool { defaults.object(forKey: rawValue) as? Bool ?? isOnAtFirst }
}
