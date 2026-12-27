import Foundation

/// The switches in the panel, from top to bottom. Each is on until the user turns it off.
enum Switch: String, CaseIterable {
    case sounds
    case drawings
    case boards = "keepBoards"

    static let isOnAtFirst = true

    var title: String {
        switch self {
        case .sounds: "Sounds"
        case .drawings: "Draw while talking"
        case .boards: "Keep my boards"
        }
    }

    func isOn(in defaults: UserDefaults) -> Bool { defaults.object(forKey: rawValue) as? Bool ?? Self.isOnAtFirst }
}
