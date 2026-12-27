import AppKit
import ApplicationServices

/// The Accessibility permission, always for every app: the shortcut has to work wherever the user is.
enum AccessibilityAccess {
    /// Never prompts. From macOS 27.3 on, the plain check also says yes when only some apps are allowed, which is not
    /// enough to watch the keyboard.
    static var isGranted: Bool {
        guard let everyApp else { return AXIsProcessTrusted() }
        return AXIsProcessTrustedWithOptions(everyApp as CFDictionary)
    }

    /// Shows the system alert, which also puts Wisp on the list in System Settings.
    static func prompt() {
        let prompting = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true as Any]
        _ = AXIsProcessTrustedWithOptions(prompting.merging(everyApp ?? [:]) { $1 } as CFDictionary)
    }

    /// Asks about all apps at once, or nil where macOS knows no other way.
    private static var everyApp: [String: Any]? {
        #if compiler(>=6.4.4)  // Xcode 27.3, the first with these constants
        if #available(macOS 27.3, *) {
            return [kAXTrustedCheckOptionTargetBundleIdentifier as String: kAXTrustedCheckTargetAllApplications as String]
        }
        #endif
        return nil
    }
}

/// Speaks a message through VoiceOver, for text that otherwise only appears on screen.
@MainActor
enum Announcer {
    /// - Parameter isUrgent: It may cut off what VoiceOver is saying. Otherwise it waits for its turn.
    static func announce(_ message: String, isUrgent: Bool = true) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: (isUrgent ? NSAccessibilityPriorityLevel.high : .medium).rawValue]
        )
    }
}
