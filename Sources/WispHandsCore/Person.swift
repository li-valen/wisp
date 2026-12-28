/// What is known of the person at the Mac while a task runs: how long ago they did something, and never what it was.
public struct Person: Sendable {
    /// Since they did anything, also move the mouse or go to another desktop. Zero while a mouse button, Command, Option, Control or Shift is down.
    public private(set) var quiet: @Sendable () -> Duration
    /// The same for the mouse alone.
    public private(set) var mouseQuiet: @Sendable () -> Duration
    /// Since a key or a click.
    public let sinceInput: @Sendable () -> Duration
    /// Since a key. If that is longer ago than `sinceInput`, a click was the last of the two.
    public let sinceTyping: @Sendable () -> Duration
    public let sinceScroll: @Sendable () -> Duration
    /// Since something that can change apps: a click, Return, a key with Command, Control or Option, a function key, or another desktop.
    public let sinceSwitch: @Sendable () -> Duration
    /// How often the clipboard has changed, and never what is on it.
    public let clipboard: @Sendable () -> Int
    /// Since Wisp has put something there for them, beside a task.
    public let sinceCopied: @Sendable () -> Duration

    /// What Wisp has done for them, as far as a task has to know it that goes on beside it.
    public enum Deed: Sendable {
        case letters, scroll
        /// Something was put on the clipboard. That is no use of any window.
        case copy
        /// A key with Command and the like, and a click: both can bring another app or window up.
        case shortcut, click
    }

    /// Without `mouseQuiet` or `sinceTyping`, nobody can tell the mouse from the keys.
    public init(
        quiet: @escaping @Sendable () -> Duration, mouseQuiet: (@Sendable () -> Duration)? = nil, sinceInput: @escaping @Sendable () -> Duration,
        sinceTyping: (@Sendable () -> Duration)? = nil, sinceScroll: @escaping @Sendable () -> Duration, sinceSwitch: @escaping @Sendable () -> Duration,
        clipboard: @escaping @Sendable () -> Int, sinceCopied: (@Sendable () -> Duration)? = nil
    ) {
        (self.quiet, self.mouseQuiet) = (quiet, mouseQuiet ?? quiet)
        (self.sinceInput, self.sinceTyping) = (sinceInput, sinceTyping ?? sinceInput)
        self.sinceScroll = sinceScroll
        self.sinceSwitch = sinceSwitch
        (self.clipboard, self.sinceCopied) = (clipboard, sinceCopied ?? { Self.long })
    }

    /// Nobody has touched anything for a very long time.
    public static let away = Person(quiet: { long }, sinceInput: { long }, sinceScroll: { long }, sinceSwitch: { long }, clipboard: { 0 })
    private static let long: Duration = .seconds(1_000_000)

    /// Since anything that they can do in an app: a key, a click or a scroll. Moving the mouse does nothing there.
    public var sinceUse: @Sendable () -> Duration { { [sinceInput, sinceScroll] in min(sinceInput(), sinceScroll()) } }

    /// The same for something that they have asked for at that moment. Until then their hands were on the keys or the mouse only to ask, so nobody waits until
    /// they have rested from that.
    func asking(at moment: ContinuousClock.Instant) -> Person {
        var next = self
        (next.quiet, next.mouseQuiet) = (Self.since(moment, quiet), Self.since(moment, mouseQuiet))
        return next
    }

    private static func since(_ moment: ContinuousClock.Instant, _ quiet: @escaping @Sendable () -> Duration) -> @Sendable () -> Duration {
        {
            // In this order: what they did to ask lies only a few milliseconds before.
            let age = moment.duration(to: .now), time = quiet()
            return time < age ? time : long
        }
    }
}

/// macOS tells that the person has gone to another desktop a moment after another app is in front because of that.
public enum DesktopNews {
    /// Returns once it would have told. After a stop as well: whoever gives a front back before that may pull them away from where they have gone.
    public static func arrive(within time: Duration) async {
        await Task {
            do { try await Task.sleep(for: time) } catch { return }  // a task of its own, so nobody cancels it
        }.value
    }
}
