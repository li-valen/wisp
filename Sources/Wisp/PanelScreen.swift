import AppKit

extension PanelPlace {
    /// Which of the screens has the pointer. At the very top it still counts, because that is where the menu bar is.
    static func screen(at pointer: CGPoint, among frames: [CGRect]) -> Int? {
        frames.firstIndex { NSMouseInRect(pointer, $0, false) }
    }
}

extension NSScreen {
    /// Nil when that display is gone.
    static func with(_ pointer: CGPoint) -> NSScreen? {
        let screens = screens
        return PanelPlace.screen(at: pointer, among: screens.map(\.frame)).map { screens[$0] }
    }
}
