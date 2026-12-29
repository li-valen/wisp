import ApplicationServices
import WispHandsCore

extension HandsTools {
    /// The real screen, mouse and keyboard. Making them asks for no permission, listens to nothing but changes of the desktop, and posts nothing: that
    /// begins with the first step of a task. On the main thread, because the keyboard layout can only be read there.
    /// - Parameters:
    ///   - isAllowed: Whether the app has the Accessibility permission. Must not make macOS ask the user.
    ///   - waking: Keeps the window of a task awake while it is covered. Capturing is not the business of this package.
    @MainActor
    public static func mac(
        isAllowed: @escaping () -> Bool = AXIsProcessTrusted, waking: any WindowWaking = NoWaking()
    ) throws -> HandsTools {
        // One desktop for all of them: it knows which app and window the task works in.
        let watch = PersonWatch.live(), person = watch.person, desktop = MacDesktop(lastTyped: { watch.lastTyped })
        // One reader for both: it knows which number belongs to which element.
        let reader = ElementReader(desktop: desktop, waking: waking)
        let hands = MacHands(reader: reader, desktop: desktop, person: watch, waking: waking)
        var tools = HandsTools(
            listing: reader, hands: hands,
            settling: ScreenSettler(events: FrontAppEvents(desktop: desktop, person: person)), watcher: StopWatcher(isAllowed: isAllowed, person: watch),
            poster: try EventPoster(layout: KeyboardLayout(), person: watch), person: person, didForThem: { watch.didForThem($0) },
            clickedWisp: { watch.clickWasForWisp() }, letsStay: { hands.mayStay() }, dropsStarting: { hands.dropStarting() }, opensEarly: { try await hands.open(early: $0) }, prepare: { MacDesktop.prepare() }
        )
        tools.opensAhead = { address, mayBeSeen in Task { await hands.openAhead(address, mayBeSeen: mayBeSeen) } }
        return tools
    }
}
