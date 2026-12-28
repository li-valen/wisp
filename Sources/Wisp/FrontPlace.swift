import Foundation
import WispHandsCore

/// Where somebody was when they asked for something: the app in front, and the window of it with the title that it had, which says which tab was shown. What
/// they have asked for belongs there, also if they have gone on by the time that it is done.
struct FrontPlace: Equatable {
    let app: pid_t
    /// Nil if nobody can say.
    var window: Int?
    var title: String?

    var ofTheHands: WispHandsCore.FrontApp { WispHandsCore.FrontApp(name: "", bundleID: "", pid: app, windowNumber: window) }

    /// Whether the other one is the same window, as far as anybody knows.
    func isSameWindow(as other: FrontPlace) -> Bool {
        guard app == other.app else { return false }
        guard let window, let there = other.window else { return true }
        return window == there
    }

    /// Whether that window shows something else by now. Only the letters count, because many titles count unread mail, and a title may grow.
    func showsAnother(than other: FrontPlace) -> Bool {
        guard isSameWindow(as: other), let title, let before = other.title else { return false }
        return title.contains(where: \.isLetter) && before.contains(where: \.isLetter) && !WispHandsCore.FrontApp.oneBeginsTheOther(title, before)
    }
}

extension AppState {
    /// Nil while Wisp itself is in front.
    var frontPlace: FrontPlace? {
        drawings.frontApp().map { app in
            let seen = frontWindow(app)
            return FrontPlace(app: app, window: seen?.number, title: seen?.title)
        }
    }

    /// Whether they are in another app or window than then, or have changed the tab there.
    func hasLeft(_ place: FrontPlace) -> Bool { frontPlace.map { !$0.isSameWindow(as: place) || $0.showsAnother(than: place) } ?? false }
}
