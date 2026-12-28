import CoreGraphics

/// An app and the window of it that matters: what the person has in front, or what a task works in.
public struct FrontApp: Equatable, Sendable {
    public let name: String
    public let bundleID: String
    /// The title of the window, or "".
    public let window: String
    /// Where that window is, in Quartz global points. Nil when the app does not say.
    public let frame: CGRect?
    /// Its process. Nil when that is not known.
    public let pid: Int32?
    /// The window server's number of the window itself, and not of a sheet on it. Nil when that is not known.
    public let windowNumber: Int?
    /// How the window can be reached right now.
    public let sight: Sight
    /// Of the app in front: when it came there. Nil if that was before the task, or if nobody has seen it.
    public let since: ContinuousClock.Instant?

    public init(
        name: String, bundleID: String, window: String = "", frame: CGRect? = nil, pid: Int32? = nil, windowNumber: Int? = nil,
        sight: Sight = .inFront, since: ContinuousClock.Instant? = nil
    ) {
        self.name = name
        self.bundleID = bundleID
        self.window = window
        self.frame = frame
        self.pid = pid
        self.windowNumber = windowNumber
        self.sight = sight
        self.since = since
    }

    /// Whatever its window is called by now, and wherever it is. Two processes can have the same name.
    public func isSame(as other: FrontApp) -> Bool {
        if let pid, let other = other.pid { return pid == other }
        return bundleID == other.bundleID && name == other.name
    }

    /// The same window, as far as anybody knows its number.
    func isIn(sameWindowAs other: FrontApp) -> Bool {
        isSame(as: other) && (windowNumber == nil || other.windowNumber == nil || windowNumber == other.windowNumber)
    }

    /// Whether it shows the same chat, tab or document as well, as far as the title says. Only its letters count, because many titles
    /// count unread mail or time. A title without any may be the phone number of a chat, and then all of it counts. Without a title on
    /// either side nothing is known, and the app decides.
    func showsSame(as other: FrontApp) -> Bool {
        guard isSame(as: other) else { return false }
        if [window, other.window].contains(where: { $0.allSatisfy(\.isWhitespace) }) { return true }
        let letters = window.filter(\.isLetter)
        return letters == other.window.filter(\.isLetter) && (!letters.isEmpty || window == other.window)
    }

    /// Whether the window may be about the same as before: many titles only grow, as "Trains" to "Trains to Lisbon", and some apps add that a document was edited.
    func mayShowSame(as other: FrontApp) -> Bool { showsSame(as: other) || isSame(as: other) && Self.oneBeginsTheOther(window, other.window) }

    public static func oneBeginsTheOther(_ one: String, _ other: String) -> Bool {
        let titles = [one, other].map { $0.filter(\.isLetter) }
        return !titles.contains("") && (titles[0].hasPrefix(titles[1]) || titles[1].hasPrefix(titles[0]))
    }

    /// The app alone, for whatever window it names now.
    var withoutWindow: FrontApp { FrontApp(name: name, bundleID: bundleID, pid: pid) }
    func with(window number: Int) -> FrontApp { FrontApp(name: name, bundleID: bundleID, pid: pid, windowNumber: number) }
}

/// How the window that a task works in can be reached.
public enum Sight: Equatable, Sendable {
    /// Its app is in front, and the window or a sheet of it has the focus there.
    case inFront
    /// On the screen, but not that. Also while the person uses another window of the same app.
    case behind
    /// On another desktop, or a tab that is not shown.
    case elsewhere
    /// The app is hidden, or the window minimized.
    case hidden
    /// The window is gone.
    case closed
}

/// Set for a short command, such as "press Return", which somebody has said a moment ago. It comes between the steps of an answer that knows its numbers, so
/// it uses the reader without telling it anything. And nobody has asked for a task, so no window is woken: for that macOS shows its sign of sharing.
public enum ShortDoing {
    @TaskLocal public static var isOn = false
}

/// The one place that says which apps are left out of every list and picture that Wisp makes.
public enum LeftOutApps {
    public static func contains(_ bundleID: String) -> Bool { bundleIDs.contains(bundleID) }

    /// Password managers, and what macOS has for passwords. The list is Freefall's (`PasswordManagers.swift`, MIT, see THIRD_PARTY.md).
    private static let bundleIDs: Set<String> = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx", "com.bitwarden.desktop", "org.keepassxc.keepassxc",
        "com.dashlane.dashlanephonefinal", "com.dashlane.Dashlane", "com.lastpass.LastPass", "me.proton.pass.electron", "ch.protonmail.pass",
        "com.apple.keychainaccess", "com.apple.Passwords", "com.apple.SecurityAgent",
    ]
}
