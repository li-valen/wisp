import WispHandsCore

/// Whether a control that is called something else now can be the same one.
enum ControlName {
    /// Buttons and tabs count things and show the time: "Save (3)", "Inbox 12", "Timer 4:59". In a row, a cell or a link a
    /// number says which one it is, as in "Invoice 1041".
    static func isSame(_ one: String, _ other: String, kind: ElementKind) -> Bool {
        if one == other { return true }
        guard ![.row, .cell, .link].contains(kind) else { return false }
        let (plain, otherPlain) = (withoutCount(one), withoutCount(other))
        // The "2" and the "3" of a list of pages are nothing but numbers.
        return !plain.isEmpty && plain == otherPlain
    }

    private static func withoutCount(_ name: String) -> String {
        name.replacing(#/\d{1,2}:\d{2}(:\d{2})?/#, with: "")
            .replacing(#/[(\[]\s*\d[\d.,]*\+?\s*[)\]]/#, with: "")
            .replacing(#/\d[\d.,]*\+?\s*$/#, with: "")
            .filter { !$0.isWhitespace }
    }
}
