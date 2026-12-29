import SwiftUI
import WispDoor

/// Under More, folded away: whether Claude Code can use Wisp, and when it last did.
struct DoorSection: View {
    static let title = "Claude Code"
    private static let tip = "Claude Code can ask Wisp for a task, look at your screens and send steps, if you let it."

    @ObservedObject var door: Door
    let clipboard: Clipboard
    let asksBeforeRisky: Bool
    @Binding var isOpen: Bool

    var body: some View {
        FoldRow(title: Self.title, note: note, tip: Self.tip, isOpen: $isOpen) {
            DoorRow(door: door, clipboard: clipboard, asksBeforeRisky: asksBeforeRisky)
        }
    }

    private var note: String {
        guard door.isOn else { return "Off" }
        if door.problem != nil { return "Doesn't work" }
        return door.lastVisit.map { "Used at \($0.time)" } ?? "On"
    }
}

/// The switch that lets Claude Code use Wisp, and what has to be done once for it.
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
        if let visit = door.lastVisit { return "\(visit.name) used it at \(visit.time)." }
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

private extension Door.Visit {
    var time: String { at.formatted(date: .omitted, time: .shortened) }
}

/// When Wisp takes pictures by itself, at the foot of the panel. It has to be true with the switch on as well, and still be one line.
struct LookPromise: View {
    private static let looks = """
    It takes pictures of your screens while you hold the keys or talk here, with a typed question, and while it does something for you.
    """
    private static let looksAlong = " While it guides you, also after you have done something, as long as “\(Switch.lookAlong.title)” is on."
    private static let looksForOthers = " And when Claude Code asks for one, because you let it use Wisp."

    @ObservedObject var door: Door
    @ObservedObject var guide: GuideDesk

    var body: some View {
        Text(Self.words(isDoorOpen: door.isOn, isLookingAlong: guide.isOn && guide.state?.isLookingAlong == true)).panelCaption()
            .help(Self.looks + Self.looksAlong + (door.isOn ? Self.looksForOthers : ""))
    }

    static func words(isDoorOpen: Bool, isLookingAlong: Bool) -> String {
        if isLookingAlong { return "Looks along until the guide is over." }
        return isDoorOpen ? "Looks when you or Claude Code ask." : "Wisp looks only when you ask."
    }
}
