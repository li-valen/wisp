import WispHandsCore

extension HandsTools {
    /// The real screen, mouse and keyboard. Making them asks for no permission, listens to nothing and posts nothing: that
    /// begins with the first step of a task. On the main thread, because the keyboard layout can only be read there.
    @MainActor
    public static func mac() throws -> HandsTools {
        let desktop = MacDesktop()
        // One reader for both: it knows which number belongs to which element.
        let reader = ElementReader(desktop: desktop)
        return HandsTools(
            listing: reader, hands: MacHands(reader: reader, desktop: desktop), settling: ScreenSettler(),
            watcher: StopWatcher(), poster: try EventPoster(layout: KeyboardLayout()), prepare: { MacDesktop.prepare() }
        )
    }
}
