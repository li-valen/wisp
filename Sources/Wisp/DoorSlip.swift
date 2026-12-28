import Foundation
import WispCore
import WispHandsCore

extension SlipText {
    /// Who wants what. As with the person's own words, others may see the screen, so a password is not on it.
    static func task(_ words: String, for sender: String) -> SlipText? {
        Secrets.isOne(words) ? pieces(of: "\(sender) uses Wisp").first : question(words, from: sender)
    }

    /// Who carries out steps and where, for the slip beside the ember. What they type is not on it.
    /// - Parameter app: The one that the steps are about, which the person need not have in front.
    static func steps(_ steps: [HandStep], in app: String?, for sender: String) -> SlipText? {
        let count = steps.count == 1 ? "1 step" : "\(steps.count) steps"
        // The first one mostly goes where the others are done.
        let place: String? = switch steps.first?.command {
        case let .open(name): name.contains("/") || name.contains(":") ? nil : name
        case let .focus(name): name
        default: app
        }
        let words = [count, place.flatMap { $0.isEmpty ? nil : "in \($0)" }].compactMap { $0 }.joined(separator: " ")
        return pieces(of: "\(sender): \(words)").first
    }

    /// What is left of a slip that could be read by now: "Claude Code". Nil for one that still wants something from them.
    var sign: SlipText? {
        let words = lines.joined(separator: " ")
        return words.firstIndex(of: ":").flatMap { SlipText.pieces(of: String(words[..<$0])).first }
    }

    /// It cannot go on without the person.
    static func waiting(for wait: HandsWait, _ sender: String) -> SlipText? {
        switch wait {
        case .window: pieces(of: "\(sender) waits until you pause.").first
        case .hands: pieces(of: "\(sender) needs your mouse and keyboard for a second.").first
        }
    }
}
