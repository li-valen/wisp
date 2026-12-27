import ApplicationServices

/// Calls that macOS has and its SDK does not list. They are looked up by name: a macOS without them only does without what needs them.
enum WindowCalls {
    private typealias NumberOf = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private static let numberOf: NumberOf? = found("_AXUIElementGetWindow").map { unsafeBitCast($0, to: NumberOf.self) }

    /// The window server's number of the window that holds the element, or of the sheet. Nil when nobody can say.
    static func number(of element: AXUIElement) -> Int? {
        var number: CGWindowID = 0
        guard let numberOf, numberOf(element, &number) == .success, number != 0 else { return nil }
        return Int(number)
    }

    /// In whatever this process has loaded.
    private static func found(_ name: String) -> UnsafeMutableRawPointer? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)
    }
}
