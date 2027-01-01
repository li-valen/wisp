import AppKit

/// Where Wisp puts what the user asked it to copy. It can only write: nothing in Wisp reads the clipboard.
@MainActor
struct Clipboard {
    /// False when it did not get there.
    private let put: (NSPasteboardItem) -> Bool
    /// How often it has changed, whoever did it, and never what is on it.
    let changes: () -> Int
    private let own = Own()

    /// The last change that Wisp has made, and whether it was several lines. Never what it was.
    private final class Own {
        var last: (change: Int, hasLines: Bool)?
        var onWrite: () -> Void = {}
    }

    /// Called after each change that Wisp has made.
    func noting(_ onWrite: @escaping () -> Void) { own.onWrite = onWrite }

    static let general = Clipboard(.general)

    init(write: @escaping (NSPasteboardItem) -> Bool, changes: @escaping () -> Int = { 0 }) { (put, self.changes) = (write, changes) }

    init(_ pasteboard: NSPasteboard) {
        self.init(write: { item in
            pasteboard.clearContents()
            return pasteboard.writeObjects([item])
        }, changes: { pasteboard.changeCount })
    }

    /// Whether several lines of Wisp's are on it. In a terminal each would run.
    var hasOwnLines: Bool { own.last.map { $0.hasLines && $0.change == changes() } ?? false }

    func write(_ text: String) -> Bool {
        let item = NSPasteboardItem()
        return item.setString(text, forType: .string) && write(item, hasLines: text.contains(where: \.isNewline))
    }

    func write(png: Data) -> Bool {
        let item = NSPasteboardItem()
        return item.setData(png, forType: .png) && write(item)
    }

    /// One thing in two forms. Apps take the first that they know, and the picture is what all of them know.
    func write(png: Data, pdf: Data) -> Bool {
        let item = NSPasteboardItem()
        return item.setData(png, forType: .png) && item.setData(pdf, forType: .pdf) && write(item)
    }

    private func write(_ item: NSPasteboardItem, hasLines: Bool = false) -> Bool {
        guard put(item) else { return false }
        own.last = (changes(), hasLines)
        own.onWrite()
        return true
    }
}
