/// What is known of the person at the Mac while a task runs: how long ago they did something, and never what it was.
public struct Person: Sendable {
    /// Since they did anything, also move the mouse or go to another desktop. Zero while a mouse button, Command, Option, Control or Shift is down.
    public let quiet: @Sendable () -> Duration
    /// Since a key or a click.
    public let sinceInput: @Sendable () -> Duration
    public let sinceScroll: @Sendable () -> Duration
    /// Since something that can change apps: a click, Return, a key with Command, Control or Option, a function key, or another desktop.
    public let sinceSwitch: @Sendable () -> Duration
    /// How often the clipboard has changed, and never what is on it.
    public let clipboard: @Sendable () -> Int

    public init(
        quiet: @escaping @Sendable () -> Duration, sinceInput: @escaping @Sendable () -> Duration,
        sinceScroll: @escaping @Sendable () -> Duration, sinceSwitch: @escaping @Sendable () -> Duration,
        clipboard: @escaping @Sendable () -> Int
    ) {
        self.quiet = quiet
        self.sinceInput = sinceInput
        self.sinceScroll = sinceScroll
        self.sinceSwitch = sinceSwitch
        self.clipboard = clipboard
    }

    /// Nobody has touched anything for a very long time.
    public static let away = Person(quiet: { long }, sinceInput: { long }, sinceScroll: { long }, sinceSwitch: { long }, clipboard: { 0 })
    private static let long: Duration = .seconds(1_000_000)

    /// The same for something that they have asked for at that moment. Until then their hands were on the keys or the mouse only to ask, so nobody waits until
    /// they have rested from that.
    func asking(at moment: ContinuousClock.Instant) -> Person {
        Person(quiet: { [quiet] in
            // In this order: what they did to ask lies only a few milliseconds before.
            let age = moment.duration(to: .now), time = quiet()
            return time < age ? time : Self.long
        }, sinceInput: sinceInput, sinceScroll: sinceScroll, sinceSwitch: sinceSwitch, clipboard: clipboard)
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
