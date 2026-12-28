import SwiftUI
import WispDoor

/// The switch that lets Claude Code use Wisp, and what has to be done once for it. It stands behind More.
struct DoorRow: View {
    @ObservedObject var door: Door
    let clipboard: Clipboard
    let asksBeforeRisky: Bool
    /// Whether the clipboard took it. Nil before the first click.
    @State private var copied: Bool?

    /// Two lines of text, or the button. What is below the switch always has it, so nothing moves when either comes or goes.
    private static let lineHeight: CGFloat = 30

    init(door: Door, clipboard: Clipboard, asksBeforeRisky: Bool, copied: Bool? = nil) {
        (self.door, self.clipboard, self.asksBeforeRisky) = (door, clipboard, asksBeforeRisky)
        _copied = State(initialValue: copied)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Toggle(isOn: Binding { door.isOn } set: { door.turn(on: $0) }) {
                Text(DoorProblem.switchName).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(InkSwitchStyle())
            .help("Programs that run as you can then ask Wisp for a task, for pictures of your screens, and for single steps. Nothing from a network can.")
            HStack(spacing: 8) {
                Text(note).panelCaption()
                Spacer(minLength: 0)
                if hasButton {
                    Button(copied == true ? "Copied" : "Copy", action: copy).buttonStyle(PillStyle(seed: "Copy command"))
                        .help(Self.command()).accessibilityLabel(copied == true ? "Copied" : "Copy the command for Terminal")
                }
            }
            .frame(minHeight: Self.lineHeight, alignment: hasButton ? .center : .top)
        }
    }

    private var hasButton: Bool { door.isOn && door.problem == nil }

    private var note: String {
        guard door.isOn else { return "It then sees your screens, clicks and types." + (asksBeforeRisky ? " Risky steps still ask you." : "") }
        if let problem = door.problem { return problem }
        if copied == false { return "The clipboard didn't take it. Try\u{A0}once\u{A0}more." }
        if let visit = door.lastVisit { return "\(visit.name) used it at \(visit.at.formatted(date: .omitted, time: .shortened))." }
        return copied == true ? "Paste it in Terminal once, then start Claude Code again." : "Copy the command and run it once in Terminal."
    }

    private func copy() { copied = clipboard.write(Self.command()) }

    /// What makes this copy of Wisp known to Claude Code, for all projects.
    static func command(for program: String = Bundle.main.executablePath ?? CommandLine.arguments[0]) -> String {
        let isPlain = program.allSatisfy { $0.isLetter || $0.isNumber || "/._-".contains($0) }
        let path = isPlain ? program : "'" + program.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "claude mcp add --scope user wisp -- \(path) --mcp"
    }
}

/// When Wisp takes pictures by itself, at the foot of the panel. It has to be true with the switch on as well.
struct LookPromise: View {
    @ObservedObject var door: Door

    var body: some View { Text(door.isOn ? "It looks when you or Claude Code ask." : "It looks when you hold the keys or ask.").panelCaption() }
}
