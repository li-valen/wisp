import AppKit
import ApplicationServices
import os

/// What the person has selected in the app in front, as far as it goes along with a check of a proof.
struct SelectedText: Equatable, Sendable {
    static let longest = 6000
    /// An app that takes longer to answer is not waited for. The picture is enough.
    private static let limit: Duration = .milliseconds(100)

    let text: String
    /// Whether there was more of it.
    let isCut: Bool

    /// Nil when there is nothing to read in it.
    init?(_ selection: String?) {
        guard let whole = selection?.trimmingCharacters(in: .whitespacesAndNewlines), !whole.isEmpty else { return nil }
        text = String(whole.prefix(Self.longest))
        isCut = text.endIndex < whole.endIndex
    }

    /// Asks the app in front, never prompting. Nil without the permission, without a selection, and for Wisp's own panel.
    @MainActor
    static func ofFrontApp() async -> SelectedText? {
        guard AccessibilityAccess.isGranted, let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let process = app.processIdentifier
        return SelectedText(await within(limit) { selection(inApp: process) })
    }

    /// What `read` returns, or nil once the time is up. `read` runs on a thread of its own, because an app that hangs would hold up
    /// whoever asks it.
    static func within(_ limit: Duration, _ read: @escaping @Sendable () -> String?) async -> String? {
        await withCheckedContinuation { continuation in
            let waiting = OSAllocatedUnfairLock<CheckedContinuation<String?, Never>?>(initialState: continuation)
            let finish = { @Sendable (text: String?) in
                let first = waiting.withLock { waiting in
                    defer { waiting = nil }
                    return waiting
                }
                first?.resume(returning: text)
            }
            let queue = DispatchQueue.global(qos: .userInitiated)
            queue.async { finish(read()) }
            queue.asyncAfter(deadline: .now() + limit / .seconds(1)) { finish(nil) }
        }
    }

    /// Reads the selection of one element through its attributes. A password field is not asked for it, and neither is an element that
    /// does not say what it is.
    static func selection(_ attribute: (String) -> String?) -> String? {
        guard let role = attribute(kAXRoleAttribute), role != kAXSecureTextFieldSubrole,
              attribute(kAXSubroleAttribute) != kAXSecureTextFieldSubrole else { return nil }
        return attribute(kAXSelectedTextAttribute)
    }

    // MARK: - Accessibility

    private static func selection(inApp process: pid_t) -> String? {
        let app = patient(AXUIElementCreateApplication(process))
        guard let focused = value(of: kAXFocusedUIElementAttribute, in: app), CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = patient(focused as! AXUIElement)  // the type was checked above
        return selection { value(of: $0, in: element) as? String }
    }

    /// Set for this element only. For the whole system it would also change what other parts of Wisp ask for.
    private static func patient(_ element: AXUIElement) -> AXUIElement {
        AXUIElementSetMessagingTimeout(element, Float(limit / .seconds(1)))
        return element
    }

    /// Nil for every failure: an app that says nothing about its text is common, and the picture shows it anyway.
    private static func value(of attribute: String, in element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
}
