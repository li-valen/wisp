import AppKit

/// Where Wisp puts what the user asked it to copy. It can only write: nothing in Wisp reads the clipboard.
@MainActor
struct Clipboard {
    /// False when it did not get there.
    private let put: (NSPasteboardItem) -> Bool

    static let general = Clipboard(.general)

    init(write: @escaping (NSPasteboardItem) -> Bool) { put = write }

    init(_ pasteboard: NSPasteboard) {
        put = { item in
            pasteboard.clearContents()
            return pasteboard.writeObjects([item])
        }
    }

    func write(_ text: String) -> Bool {
        let item = NSPasteboardItem()
        return item.setString(text, forType: .string) && put(item)
    }

    /// One thing in two forms. Apps take the first that they know, and the picture is what all of them know.
    func write(png: Data, pdf: Data) -> Bool {
        let item = NSPasteboardItem()
        return item.setData(png, forType: .png) && item.setData(pdf, forType: .pdf) && put(item)
    }
}
