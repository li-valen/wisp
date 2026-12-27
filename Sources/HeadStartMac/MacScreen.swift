import AppKit
import HeadStartCore

/// Tells whether the screen is still the same, without taking a picture. It asks for nothing that needs a permission, and reads
/// neither names nor titles.
@MainActor
public enum MacScreen {
    /// - Parameter isCircled: Whether something was circled in this hold, which only the app knows.
    public static func mark(isCircled: Bool = false) -> ScreenMark {
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return ScreenMark(
            front: front(app: app, windows: windows), displays: NSScreen.screens.map(\.frame), pointer: NSEvent.mouseLocation,
            inputs: inputs, isCircled: isCircled
        )
    }

    /// The app, its frontmost ordinary window and where that is. The list comes front to back.
    static func front(app: pid_t?, windows: [[String: Any]]) -> String {
        guard let app else { return "" }
        guard let window = windows.first(where: { isOrdinary($0, of: app) }) else { return "\(app)" }
        let number = window[kCGWindowNumber as String] as? Int ?? 0
        let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
        let place = ["X", "Y", "Width", "Height"].map { String(Int(bounds[$0] ?? 0)) }.joined(separator: ",")
        return "\(app)/\(number)/\(place)"
    }

    static func hasWindow(app: pid_t) -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (windows as? [[String: Any]] ?? []).contains { isOrdinary($0, of: app) }
    }

    private static func isOrdinary(_ window: [String: Any], of app: pid_t) -> Bool {
        window[kCGWindowOwnerPID as String] as? pid_t == app && window[kCGWindowLayer as String] as? Int == 0
    }

    /// How many keys were pressed since the Mac started, modifiers not included. Only a number, and it needs no permission.
    public static var keyPresses: UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }

    /// Only how many there were. Keys are counted on their own: another key ends the hold.
    private static var inputs: UInt32 {
        [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel].reduce(0) { sum, type in
            sum &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: type)
        }
    }
}
