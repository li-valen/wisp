// The rules about layers come from Freefall's ElementContext.swift (MIT, see THIRD_PARTY.md).
import CoreGraphics

extension NodeOutline {
    /// Opens on top of a window for a moment: a menu, popover, sheet or dialog. What it holds is listed first.
    var isOnTop: Bool {
        ["AXMenu", "AXPopover"].contains(role) || isDialog
    }

    /// Its words say what an OK button in it does.
    public var isDialog: Bool {
        ["AXSheet", "AXDialog"].contains(role)
            || ["AXDialog", "AXSystemDialog", "AXApplicationDialog", "AXApplicationAlertDialog"].contains(subrole)
    }

    var isPage: Bool { role == "AXWebArea" }

    /// What it holds can move while its window stays. Some parts of a page never do, but nobody says which.
    var scrolls: Bool { isPage || role == "AXScrollArea" }

    /// Shows only the part of its children that lies inside its own frame. Other containers may be smaller than what they
    /// hold, above all in web pages.
    var cutsOffChildren: Bool {
        ["AXWindow", "AXScrollArea", "AXWebArea"].contains(role)
    }

    /// The frame, unless it is too small to show anything.
    var solidFrame: CGRect? { frame.flatMap(ScreenPart.solid) }
}

/// Which part of an element can be seen.
enum ScreenPart {
    static func solid(_ frame: CGRect) -> CGRect? {
        let isUsable = [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite)
        return isUsable && frame.width > 1 && frame.height > 1 ? frame : nil
    }

    /// Nil when nothing of the frame is inside `clip`. Without a clip it is all there.
    static func of(_ frame: CGRect, in clip: CGRect?) -> CGRect? {
        solid(clip.map(frame.intersection) ?? frame)
    }

    /// The part on the screen that shows most of it. Without screens, all of it.
    static func of(_ frame: CGRect, on screens: [CGRect]) -> CGRect? {
        guard !screens.isEmpty else { return solid(frame) }
        return screens.compactMap { of(frame, in: $0) }.max { $0.width * $0.height < $1.width * $1.height }
    }
}
