/// The item of a menu that a shortcut stands for, as long as the window of the task is not in front.
extension ElementReader {
    /// Reading all menus of an app can take that long. What was found by then is kept.
    private static var menuTime: Duration { .milliseconds(300) }

    /// Nil in front, where the key itself is pressed, in a browser, whose pages have their own way, and in an app for passwords.
    func shortcut(of command: HandCommand, in app: FrontApp?, kind: ElementKind?) throws -> ShortcutItem? {
        guard case let .key(chord, _) = command, chord.mayBeInMenu, !(kind?.isText == true && chord.isDoneByText),
              let app, let pid = app.pid, ![.inFront, .closed].contains(app.sight), !desktop.takesScripts, !leavesOut(app.bundleID) else { return nil }
        do {
            return try menus.item(for: chord, of: pid, in: desktop.menuBar, until: now() + Self.menuTime, now: now)
        } catch let error as AccessError where ![.busy, .notAllowed].contains(error) {
            return nil  // it has no menus
        }
    }
}
