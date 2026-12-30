import HeadStartCore
import SwiftUI

/// What the user can turn on and off in one place, a line for each. A new `Switch` gets its line by itself, where its `place` says.
struct SwitchLines: View {
    let place: Switch.Place
    let defaults: UserDefaults

    var body: some View {
        VStack(alignment: .leading, spacing: MoreSpace.line) {
            ForEach(Switch.at(place), id: \.self) { SwitchRow($0, defaults: defaults) }
        }
    }
}

/// Two with short names, side by side: the everyday ones, and what else comes along with the voice.
struct SwitchPair: View {
    let place: Switch.Place
    let defaults: UserDefaults

    var body: some View {
        HStack(spacing: 24) { ForEach(Switch.at(place), id: \.self) { SwitchRow($0, defaults: defaults) } }
    }
}

/// The first takes the room that the short second one leaves.
struct KeepingSwitches: View {
    let defaults: UserDefaults

    var body: some View {
        HStack(spacing: 14) {
            SwitchRow(.boards, defaults: defaults)
            SwitchRow(.updates, defaults: defaults).fixedSize()
        }
    }
}

private struct SwitchRow: View {
    private let title: String, tip: String?
    @AppStorage private var isOn: Bool

    init(_ name: Switch, defaults: UserDefaults) {
        (title, tip) = (name.title, name.tip(in: defaults))
        _isOn = AppStorage(wrappedValue: name.isOnAtFirst, name.rawValue, store: defaults)
    }

    var body: some View {
        Toggle(isOn: $isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(InkSwitchStyle())
            .help(tip ?? "")
    }
}

extension Switch {
    /// What the title leaves open, shown when the pointer rests on the line.
    func tip(in defaults: UserDefaults) -> String? {
        switch self {
        case .updates: "Asks GitHub once a day for the newest number. Installs nothing."
        case .watchTasks:
            "While Wisp does something for you, it follows what happens on the screen. macOS shows that the screen is shared until the task is over."
        case .lookAlong:
            "While Wisp guides you, it notices what you have clicked, and may show Claude one picture after that to find the next step. With this off, say “next”."
        case .headStart: Self.headStartTip(in: defaults)
        case .speakAnswers:
            "With this off, or while the sound of your Mac is, every sentence stands beside the ember instead. You can also say “write your answers” or “talk to me again”."
        case .captions:
            "What Wisp says stands beside the ember while it says it, unless the answer shows you something. You can also say “captions off” or “captions on”."
        case .askBeforeRisky:
            "Wisp asks before it sends something, deletes it for good, pays, or hands in your details or signature. It also asks if it would restart your Mac, log you out or run a command as administrator and you didn't ask for that. Everything else it just does. Esc twice stops it."
        case .sounds, .drawings, .boards, .hintsFirst: nil
        }
    }

    private static func headStartTip(in defaults: UserDefaults) -> String {
        let what = "While you hold the keys, Wisp looks at your screens and asks Claude as soon as you pause. You see and hear nothing of it until you let go."
        // Counters that cannot be read start again at zero with the next question.
        guard let record = try? GuessRecord.saved(in: defaults), record.sent > 0 else { return what }
        let wasted = record.wasted.input + record.wasted.output
        let right = " \(record.right) of \(record.sent) early questions were right."
        let cost = wasted > 0 ? " The others cost about \(wasted.formatted()) tokens." : ""
        return what + right + cost + (record.mayGuessAtAll ? "" : " Wisp now waits a while before it tries again.")
    }
}
