// That Open and Save panels belong to a process of macOS comes from Freefall's Executor.swift (MIT, see THIRD_PARTY.md).
import CoreGraphics
import Foundation
import WispHandsCore

/// Which app's window is on top at a place, by what the window server says. That needs no permission: only the owner, the number, the
/// layer and the frame of a window are read, never its title or picture.
enum WindowOrder {
    struct Window: Equatable, Sendable {
        let app: pid_t
        /// 0 for ordinary windows, more for those that float above them.
        let layer: Int
        let frame: CGRect
        var opacity = 1.0
        /// The window server's own.
        var number = 0
    }

    /// From front to back.
    static func windows(_ which: CGWindowListOption = .optionOnScreenOnly) -> [Window] {
        guard let list = CGWindowListCopyWindowInfo([which, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else { return [] }
        return list.compactMap { info in
            guard let app = info[kCGWindowOwnerPID] as? pid_t, let bounds = info[kCGWindowBounds] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return Window(
                app: app, layer: info[kCGWindowLayer] as? Int ?? 0, frame: frame, opacity: info[kCGWindowAlpha] as? Double ?? 1,
                number: info[kCGWindowNumber] as? Int ?? 0
            )
        }
    }

    /// Whether an Open or Save panel lies over a window of the app: the next ordinary window below the panel is one of its own. The person may
    /// be saving something in another app meanwhile.
    static func hasFilePanel(over app: pid_t, in windows: [Window], isPanel: (pid_t) -> Bool) -> Bool {
        let shown = windows.filter { $0.opacity > 0 }
        return shown.indices.contains { index in
            guard isPanel(shown[index].app) else { return false }
            return shown[(index + 1)...].first { $0.layer == 0 && !isPanel($0.app) }?.app == app
        }
    }

    /// The ordinary windows of others that lie over the one with that number, from front to back.
    static func covers(of number: Int, in windows: [Window], without own: pid_t) -> [Window] {
        guard let index = windows.firstIndex(where: { $0.number == number }) else { return [] }
        return windows[..<index].filter { isOrdinary($0, without: [own]) && $0.frame.intersects(windows[index].frame) }
    }

    /// Those that have to be raised again once that window was in front, from front to back: whatever lies over it, and over those in turn. A window that
    /// is raised comes right behind those of the app in front, so whatever lay over it and is not raised after it would end up below it.
    /// - Parameter own: Wisp, and the app that the person goes back to: another window of that would come up over the one they write in.
    static func stack(over number: Int, in windows: [Window], without own: Set<pid_t>) -> [Window] {
        guard let index = windows.firstIndex(where: { $0.number == number }) else { return [] }
        return windows[..<index].reversed().reduce(into: [windows[index]]) { stack, window in
            if isOrdinary(window, without: own), stack.contains(where: { $0.frame.intersects(window.frame) }) { stack.append(window) }
        }.dropFirst().reversed()
    }

    private static func isOrdinary(_ window: Window, without own: Set<pid_t>) -> Bool {
        window.layer == 0 && window.opacity > 0 && !own.contains(window.app)
    }

    /// Where a window is of which only the number is known. Never in front, because nobody can tell that.
    static func sight(of number: Int?, onScreen windows: [Window], all: () -> [Window]) -> Sight {
        // An app that has opened no window here has it on another desktop.
        guard let number else { return .elsewhere }
        if windows.contains(where: { $0.number == number }) { return .behind }
        return all().contains { $0.number == number } ? .elsewhere : .closed
    }

    /// Apps also have small ones that nobody ever sees.
    static func hasWindow(_ app: pid_t, in windows: [Window]) -> Bool {
        windows.contains { $0.app == app && $0.layer == 0 && $0.opacity > 0 && $0.frame.width >= smallest && $0.frame.height >= smallest }
    }

    private static let smallest = 60.0

    static func isMenuOpen(in windows: [Window], without own: pid_t) -> Bool {
        windows.contains { $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) && $0.opacity > 0 && $0.app != own }
    }

    /// The process that shows them for all apps. Its windows belong to no app that accessibility could be asked about.
    static let filePanels = "com.apple.appkit.xpc.openAndSavePanelService"

    /// The owners of the windows there, from the top down to the first ordinary one. Without those that only look like a cover:
    /// invisible ones, and floating ones as large as a screen, as the Dock and drawing tools have them, which let clicks through.
    static func apps(at point: CGPoint, in windows: [Window], screens: [CGRect], without own: pid_t) -> [pid_t] {
        let there = windows.filter { window in
            let coversScreen = window.layer > 0 && screens.contains { window.frame.contains($0) }
            return window.app != own && window.opacity > 0 && window.frame.contains(point) && !coversScreen
        }
        let floating = there.prefix { $0.layer != 0 }
        let all = floating + there.dropFirst(floating.count).prefix(1)
        return all.map(\.app).reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }
}
