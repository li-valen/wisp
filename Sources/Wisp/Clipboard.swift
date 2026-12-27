import AppKit

/// Where Wisp puts what the user asked it to copy. It can only write: nothing in Wisp reads the clipboard.
@MainActor
struct Clipboard {
    /// False when the text did not get there.
    let write: (String) -> Bool

    static let general = Clipboard(.general)

    init(write: @escaping (String) -> Bool) { self.write = write }

    init(_ pasteboard: NSPasteboard) {
        write = { text in
            pasteboard.clearContents()
            return pasteboard.setString(text, forType: .string)
        }
    }
}
