import Foundation
import WispCanvas
import WispCore
import WispVisuals

/// A board that a text may stand on, on the screen or on the shelf.
protocol TextSheet: Identifiable where ID == UUID {
    /// The sheet whose text goes on here. Only Wisp says so, when a sheet is full.
    var continues: UUID? { get }
    var isText: Bool { get }
    var page: TextPage? { get }
    var board: LiveVisual { get }
    var lostLines: Int { get }
}

extension OpenBoard: TextSheet {
    var isText: Bool { page != nil }
    var page: TextPage? { board.page }
    /// On the screen a sheet of text has room for more. A file ends where the text does.
    var paperOfFile: CGSize { isText ? CGSize(width: paper.width, height: laidOut.size.height) : paper }
}

extension ShelfEntry: TextSheet {
    var isText: Bool { kind == MathBoardKind.text.rawValue }
    var page: TextPage? { board.page }
}

/// A text that has no room on one board goes on on the next, "Reply (2)". It is still one text, and its lines are counted through.
///
/// Which sheets belong together is never worked out from a title: "Reply (2)" can also be what Claude calls another version.
enum ContinuedText {
    /// The sheets of the text that this one is a part of, in their order. Only itself when there is no other.
    static func sheets<Sheet: TextSheet>(of sheet: Sheet, among all: [Sheet]) -> [Sheet] {
        guard sheet.isText else { return [sheet] }
        let texts = all.filter { $0.id != sheet.id && $0.isText } + [sheet]
        // No more steps than there are sheets, or a damaged file could lead in a circle.
        let back = sequence(first: sheet) { later in texts.first { $0.id == later.continues } }.prefix(texts.count)
        let first = Array(back).last ?? sheet
        return Array(sequence(first: first) { before in texts.first { $0.continues == before.id } }.prefix(texts.count))
    }

    /// All that is written on them.
    static func page(of sheets: [some TextSheet]) -> TextPage { TextPage(lines: sheets.compactMap(\.page).flatMap(\.lines)) }

    /// The text as if one board had room for all of it, for Claude, who has nothing to do with sheets.
    static func whole(_ sheets: [some TextSheet]) -> LiveVisual {
        guard sheets.count > 1 else { return sheets.first?.board ?? LiveVisual() }
        let focused = sheets.compactMap(\.board.math.focusedID).last
        return LiveVisual(math: MathBoard(kind: .text, title: sheets[0].board.title, focusedID: focused, page: page(of: sheets)))
    }

    /// "Reply (2)" after "Reply", or the next number that is not `taken`.
    static func title(after title: String, besides taken: [String] = []) -> String {
        let (name, number) = parts(of: title)
        return sequence(first: number + 1) { $0 + 1 }.lazy.map { name.isEmpty ? "(\($0))" : "\(name) (\($0))" }.first { !taken.contains($0) } ?? title
    }

    private static func parts(of title: String) -> (name: String, number: Int) {
        guard let match = title.wholeMatch(of: #/(?:(.*\S) )?\((\d{1,2})\)/#), let number = Int(match.output.2), number > 1 else { return (title, 1) }
        return (match.output.1.map(String.init) ?? "", number)
    }
}
