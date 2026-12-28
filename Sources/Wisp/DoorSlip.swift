import Foundation
import WispHandsCore

extension SlipText {
    /// Who carries out steps and where, for the slip beside the ember. What they type is not on it.
    /// - Parameter front: The app that the person has in front.
    static func steps(_ steps: [HandStep], in front: String?, for sender: String) -> SlipText? {
        let count = steps.count == 1 ? "1 step" : "\(steps.count) steps"
        // The first one mostly goes where the others are done.
        let place: String? = switch steps.first?.command {
        case let .open(name): name.contains("/") || name.contains(":") ? nil : name
        case let .focus(name): name
        default: front
        }
        let words = [count, place.flatMap { $0.isEmpty ? nil : "in \($0)" }].compactMap { $0 }.joined(separator: " ")
        return pieces(of: "\(sender): \(words)").first
    }
}
