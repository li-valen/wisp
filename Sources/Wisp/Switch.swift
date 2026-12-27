import Foundation

/// The switches in the panel. Each is on until the user turns it off.
enum Switch: String, CaseIterable {
    case sounds
    case drawings

    var title: String {
        switch self {
        case .sounds: "Sounds"
        case .drawings: "Draw while talking"
        }
    }

    func isOn(in defaults: UserDefaults) -> Bool { defaults.object(forKey: rawValue) as? Bool ?? true }
}
