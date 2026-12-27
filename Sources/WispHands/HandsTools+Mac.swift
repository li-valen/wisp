import ApplicationServices
import WispHandsCore

extension HandsTools {
    /// The real screen, mouse and keyboard. Making them asks for no permission, listens to nothing and posts nothing: that
    /// begins with the first step of a task. On the main thread, because the keyboard layout can only be read there.
    /// - Parameter isAllowed: Whether the app has the Accessibility permission. Must not make macOS ask the user.
    @MainActor
    public static func mac(isAllowed: @escaping () -> Bool = AXIsProcessTrusted) throws -> HandsTools {
        // One desktop for all of them: it knows which app and window the task works in.
        let desktop = MacDesktop(), watch = PersonWatch.live(), person = watch.person
        // One reader for both: it knows which number belongs to which element.
        let reader = ElementReader(desktop: desktop)
        return HandsTools(
            listing: reader, hands: MacHands(reader: reader, desktop: desktop),
            settling: ScreenSettler(events: FrontAppEvents(desktop: desktop, person: person)), watcher: StopWatcher(isAllowed: isAllowed, person: watch),
            poster: try EventPoster(layout: KeyboardLayout(), person: watch), person: person, prepare: { MacDesktop.prepare() }
        )
    }
}
