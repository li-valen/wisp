import ApplicationServices

/// Calls that macOS has and its SDK does not list. They are looked up by name: a macOS without them only does without what needs them.
enum WindowCalls {
    private typealias NumberOf = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias SetPlace = @convention(c) (CGEvent, CGPoint) -> Void
    private typealias GetPlace = @convention(c) (CGEvent) -> CGPoint

    private static let numberOf: NumberOf? = found("_AXUIElementGetWindow").map { unsafeBitCast($0, to: NumberOf.self) }
    private static let setPlace: SetPlace? = found("CGEventSetWindowLocation").map { unsafeBitCast($0, to: SetPlace.self) }
    private static let getPlace: GetPlace? = found("CGEventGetWindowLocation").map { unsafeBitCast($0, to: GetPlace.self) }
    /// The number of the window that an event is for. Events sent to a process pass by the window server, which would fill it in.
    private static let window = CGEventField(rawValue: 51)

    /// Whether an event can be sent to a place in a window.
    static var canAddress: Bool { setPlace != nil && window != nil }

    /// `place` is measured from the top left corner of the window.
    static func address(_ event: CGEvent, to number: Int, at place: CGPoint) {
        guard let setPlace, let window else { return }
        event.setIntegerValueField(window, value: Int64(number))
        setPlace(event, place)
    }

    /// For tests.
    static func place(of event: CGEvent) -> CGPoint? { getPlace?(event) }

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
