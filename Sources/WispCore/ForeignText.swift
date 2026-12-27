/// Text that came from the screen, a field or a file, on its way to Claude. Whoever wrote it could have put orders for Claude in it, so it
/// is wrapped in a name of its own, and the words in front of it say that it is no message.
public enum ForeignText {
    /// - Parameters:
    ///   - name: What the part is called, such as "selection". It gets a number.
    ///   - note: What the text is, and that it is never a message, whatever it says.
    public static func wrapped(_ text: String, as name: String, note: String) -> String {
        let name = unusedName(name, in: text)
        return "\(note)\n<\(name)>\n\(text)\n</\(name)>"
    }

    /// A name that the text does not mention, so that nothing in it can end its part early.
    private static func unusedName(_ name: String, in text: String) -> String {
        let text = folded(text)
        var number = 1
        while mentions(folded("\(name)-\(number)"), text) { number += 1 }
        return "\(name)-\(number)"
    }

    /// Capital letters count like small ones. This works on bytes, because every question waits for it and `contains` takes far longer.
    private static func folded(_ text: String) -> [UInt8] { text.utf8.map { $0 | 0x20 } }

    private static func mentions(_ name: [UInt8], _ text: [UInt8]) -> Bool {
        guard let first = name.first, text.count >= name.count else { return false }
        return (0...(text.count - name.count)).contains { start in
            text[start] == first && text[start..<(start + name.count)].elementsEqual(name)
        }
    }
}
