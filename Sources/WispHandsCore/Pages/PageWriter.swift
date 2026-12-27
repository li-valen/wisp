import Foundation

/// Writes a page as short text that keeps what matters: "#" for headings, [words](address) for links, lists, tables, fields.
struct PageWriter {
    enum Style {
        /// To read: menus and the like in one line each, and an address only once for the same words.
        case brief
        /// The same without any addresses.
        case bare
        /// To look for something: every line of every part, and every address.
        case full
        /// The very same lines as `full`, without addresses.
        case fullBare

        var isFull: Bool { self == .full || self == .fullBare }
        var hasAddresses: Bool { self == .brief || self == .full }
    }

    /// Groups in the middle of a sentence.
    private static let inline: Set = [
        "AXStrongStyleGroup", "AXEmphasisStyleGroup", "AXCodeStyleGroup", "AXInsertStyleGroup", deleted, "AXSubscriptStyleGroup",
        superscript, "AXTimeGroup", "AXKeyboardInputStyleGroup",
    ]
    private static let superscript = "AXSuperscriptStyleGroup", deleted = "AXDeleteStyleGroup"
    private static let mainPart = "AXLandmarkMain"
    /// What stands around the main part.
    private static let around = [
        "AXLandmarkNavigation": "menu", "AXLandmarkContentInfo": "foot of the page", "AXLandmarkBanner": "top of the page",
        "AXLandmarkComplementary": "beside the text", "AXLandmarkSearch": "search", "AXApplicationDialog": "dialog",
    ]
    private static let aroundNote = "--- around the main part ---"
    private static let aroundLimit = 1_500
    private static let fieldLimit = ListLimits.valueCharacters
    /// Chromium's own words for a picture that has none.
    private static let noDescription = "To get missing image descriptions"

    private let base: URL?
    private let style: Style
    /// For what is around the main part: short, and without addresses.
    private let isQuiet: Bool
    /// Whether all of this stands between the brackets of a link or a button.
    private let isInside: Bool
    private(set) var lines = PageLines()
    private var line = ""
    private var depth = 0
    private var isCode = false
    private var hasMain = false
    private var place: PageLines.Place?
    private var partCount = 0
    /// Links that were written with their address.
    private var seen: Set<String> = []

    private init(base: URL?, style: Style, isQuiet: Bool = false, isInside: Bool = false, seen: Set<String> = []) {
        (self.base, self.style, self.isQuiet, self.isInside, self.seen) = (base, style, isQuiet, isInside, seen)
    }

    static func lines(of page: PageNode, _ style: Style = .brief) -> PageLines {
        var writer = PageWriter(base: URL(string: page.address), style: style)
        let mains = page.all(mainPart)
        if mains.count == 1 {
            writer.blocks(mains[0])
            writer.hasMain = true
            if !style.isFull, !writer.lines.texts.isEmpty { writer.add(aroundNote) }
        }
        writer.blocks(page)
        return writer.lines.texts.last == aroundNote ? writer.lines.withoutLast : writer.lines
    }

    // MARK: - Lines

    private mutating func add(_ text: String) { lines.add(text, in: place) }

    private mutating func endLine() {
        let text = isCode ? line.trimmingCharacters(in: .newlines) : line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        line = ""
        guard !text.isEmpty else { return }
        (isCode ? ["```", text, "```"] : [text]).forEach { add($0) }
    }

    /// The tree does not say whether two pieces touch or lie apart, as two prices do. A blank too many does no harm, and a missing one
    /// makes one number of two.
    private mutating func put(_ text: String) {
        if let last = line.last, let first = text.first, !last.isWhitespace, !first.isWhitespace, !isCode || last.isLetter && first.isLetter,
           !".,;:!?)]}%’'\"^".contains(first), !"([{$€£#@/“\"^".contains(last) {
            line += " "
        }
        line += text
    }

    private mutating func words(_ text: String) {
        put(isInside ? PageSigns.inside(text) : isCode ? text.replacingOccurrences(of: "```", with: "'''") : PageSigns.outside(text))
    }

    private mutating func blocks(_ node: PageNode) {
        node.children.forEach { write($0) }
        endLine()
    }

    /// All of it on one line, for a heading, a link or a cell.
    private mutating func oneLine(_ node: PageNode, isQuiet quiet: Bool = false, isInside inside: Bool = false) -> String {
        let quiet = quiet || isQuiet
        var writer = PageWriter(base: base, style: style, isQuiet: quiet, isInside: inside || isInside, seen: seen)
        writer.blocks(node)
        seen = writer.seen
        lines.isShort = lines.isShort || writer.lines.isShort
        return writer.lines.texts.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: quiet ? " · " : " / ")
    }

    // MARK: - Elements

    private mutating func write(_ node: PageNode) {
        switch node.role {
        case "AXStaticText": words(node.text)
        case "AXListMarker", "AXColumn": break
        case "AXLink": link(node)
        case "AXHeading": heading(node)
        case "AXTable": table(node)
        case "AXList" where !["AXDescriptionList", "AXDefinitionList"].contains(node.kind): list(node)
        case "AXImage":
            if !node.name.isEmpty, !isQuiet, !node.name.hasPrefix(Self.noDescription) { put("![\(PageSigns.inside(node.name))]") }
        case "AXButton", "AXTextField", "AXTextArea", "AXComboBox", "AXPopUpButton", "AXCheckBox", "AXRadioButton": control(node)
        default: group(node)
        }
    }

    private mutating func link(_ node: PageNode) {
        let words = node.children.isEmpty ? PageSigns.inside(node.name) : oneLine(node, isInside: true)
        guard !words.isEmpty else { return }
        guard !isQuiet else {
            lines.isShort = true
            return put(words)
        }
        guard style.hasAddresses, let address = PageAddress.short(node.address, from: base),
              seen.insert(words + "\n" + address).inserted || style.isFull else { return put("[\(words)]") }
        put("[\(words)](\(PageSigns.address(address)))")
    }

    private mutating func heading(_ node: PageNode) {
        let words = node.children.isEmpty ? PageSigns.outside(node.name) : oneLine(node)
        endLine()
        guard !words.isEmpty else { return }
        // Chromium only knows the level for a screen reader.
        let level = min(max(Int(node.text) ?? 2, 1), 6)
        add(isQuiet ? words : String(repeating: "#", count: level) + " " + words)
    }

    private mutating func control(_ node: PageNode) {
        let name = node.name.isEmpty ? "" : " " + PageSigns.inside(node.name), text = PageSigns.inside(node.text)
        let holds = text.isEmpty ? "" : ": " + ElementListText.oneLine(text, limit: Self.fieldLimit)
        switch node.role {
        case "AXButton":
            let words = node.name.isEmpty ? oneLine(node, isInside: true) : PageSigns.inside(node.name)
            if !words.isEmpty { put(isQuiet ? words : "[button \(words)]") }
        case "AXPopUpButton": put("[choice\(name)\(holds)]")
        // Chromium does not say whether it is on.
        case "AXCheckBox", "AXRadioButton": put("[choice\(name)\(["1": ", on", "0": ", off"][node.text] ?? "")]")
        case "AXTextArea": put("[text\(name)\(text.isEmpty ? "" : ": " + text)]")
        default: put(ElementKind.isPassword(role: node.role, subrole: node.kind) ? "[password field]" : "[field\(name)\(holds)]")
        }
    }

    private mutating func group(_ node: PageNode) {
        if Self.inline.contains(node.kind) { return inline(node) }
        endLine()
        if hasMain, node.kind == Self.mainPart { return }
        if let label = Self.around[node.kind], !node.isDialog || hasMain { return part(node, label) }
        if node.role == "AXWebArea" { add("(frame \(PageSigns.inside(node.name)))") }
        isCode = node.isCode(within: Self.inline)
        blocks(node)
        isCode = false
    }

    private mutating func inline(_ node: PageNode) {
        guard node.kind != Self.deleted else {
            // An old price must not look like the one that counts.
            let words = oneLine(node)
            return words.isEmpty ? () : put("~~\(words)~~")
        }
        if node.kind == Self.superscript { line += "^" }
        node.children.forEach { write($0) }
    }

    /// Something around the main part. An open dialog is what the person looks at, so it is never made shorter.
    private mutating func part(_ node: PageNode, _ label: String) {
        let label = "(\(label)\(node.name.isEmpty ? "" : " \"\(PageSigns.inside(node.name))\""))"
        guard !style.isFull else {
            let outer = place
            partCount += 1
            place = PageLines.Place(number: partCount, label: label)
            blocks(node)
            place = outer
            return
        }
        guard !node.isDialog else {
            add(label)
            blocks(node)
            return add("(end of the dialog)")
        }
        let words = oneLine(node, isQuiet: true)
        guard !words.isEmpty else { return }
        let start = PageSigns.cut(words, to: Self.aroundLimit)
        lines.isShort = lines.isShort || start != words
        add(label + " " + start + (start == words ? "" : "…"))
    }

    // MARK: - Lists and tables

    private mutating func list(_ node: PageNode) {
        endLine()
        depth += 1
        for item in node.children {
            let mark = item.children.first { $0.role == "AXListMarker" }?.text.trimmingCharacters(in: .whitespaces) ?? ""
            let start = lines.texts.count
            item.children.isEmpty ? write(item) : blocks(item)
            endLine()
            guard !isQuiet, lines.texts.count > start, !lines.texts[start].hasPrefix("  ") else { continue }
            let sign = mark.contains(where: \.isNumber) ? mark : "-"
            lines.mark(start, with: String(repeating: "  ", count: depth - 1) + sign + " ")
        }
        depth -= 1
    }

    private mutating func table(_ node: PageNode) {
        endLine()
        if !node.name.isEmpty { add("Table: " + PageSigns.outside(node.name)) }
        let rows = node.children.filter { $0.role == "AXRow" }
        if rows.contains(where: { $0.children.contains { $0.column < 0 } }) { add("(Some of its cells are merged, so columns may be shifted.)") }
        var isFirst = true
        for row in rows {
            let cells = cells(of: row)
            guard !cells.isEmpty else { continue }
            add("| " + cells.joined(separator: " | ") + " |")
            if isFirst { add("|" + String(repeating: "---|", count: cells.count)) }
            isFirst = false
        }
    }

    /// A cell that reaches over several rows is only in the first of them, so the others get an empty place.
    private mutating func cells(of row: PageNode) -> [String] {
        let mostColumns = 50
        var cells: [String] = []
        for cell in row.children where cell.role == "AXCell" {
            cells += Array(repeating: "", count: min(max(cell.column - cells.count, 0), mostColumns))
            cells.append(oneLine(cell).replacingOccurrences(of: "|", with: "\\|"))
        }
        return cells
    }
}

extension PageNode {
    /// Whether it covers the page until somebody has dealt with it.
    var isDialog: Bool { ["AXApplicationDialog", "AXApplicationAlertDialog"].contains(kind) }

    /// The parts of this kind, without looking inside them.
    func all(_ kind: String) -> [PageNode] { self.kind == kind ? [self] : children.flatMap { $0.all(kind) } }

    /// Pages fold their white space, so a line break inside a piece only comes from preformatted text. Chromium has no other sign for it.
    fileprivate func isCode(within inline: Set<String>) -> Bool {
        children.contains { child in
            guard child.role == "AXStaticText" else { return inline.contains(child.kind) && child.isCode(within: inline) }
            return child.text.contains("\n") && child.text.contains { !$0.isWhitespace }
        }
    }
}
