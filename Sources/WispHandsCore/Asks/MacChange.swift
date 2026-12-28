/// Something that changes the Mac itself. It is none of the four things that Wisp asks about: whoever has asked for it gets it without a question.
/// Only if Claude does it by itself they are asked, once in a task.
public enum MacChange: CaseIterable, Sendable {
    case restart, shutDown, logOut
    /// `sudo` in a terminal.
    case administrator
    /// A script that nobody has looked at, straight from the internet into a shell.
    case script
    /// What an app may see and use, in the privacy settings.
    case access

    /// What it does, in a question.
    var words: String {
        switch self {
        case .restart: "restarts your Mac"
        case .shutDown: "shuts your Mac down"
        case .logOut: "logs you out of your Mac"
        case .administrator: "runs with administrator rights"
        case .script: "runs a script straight from the internet"
        case .access: "changes what an app may do on your Mac"
        }
    }

    /// "I didn't ..., because you didn't answer."
    var deed: String {
        switch self {
        case .restart: "restart your Mac"
        case .shutDown: "shut your Mac down"
        case .logOut: "log you out"
        case .administrator: "run that command"
        case .script: "run that script"
        case .access: "change that"
        }
    }

    /// Whether the name says all of it. Which app has the menu bar does not matter then.
    var isAboutTheWholeMac: Bool { [.restart, .shutDown, .logOut].contains(self) }
}

/// Why Wisp asks before a step.
enum Concern: Equatable, Sendable {
    case risk(Risk)
    case change(MacChange)
}
