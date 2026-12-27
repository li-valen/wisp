import Foundation

/// Writes a page as short text that keeps what matters: "#" for headings, [words](address) for links, lists, tables, fields.
struct PageWriter {
    /// Groups in the middle of a sentence.
    private static let inline: Set = [
        "AXStrongStyleGroup", "AXEmphasisStyleGroup", "AXCodeStyleGroup", "AXInsertStyleGroup", "AXDeleteStyleGroup", "AXSubscriptStyleGroup",
        superscript, "AXTimeGroup", "AXKeyboardInputStyleGroup",
    ]
    private static let superscript = "AXSuperscriptStyleGroup"
    private static let mainPart = "AXLandmarkMain"
    /// What stands around the main part. One line each is enough.
    private static let around = [
        "AXLandmarkNavigation": "menu", "AXLandmarkContentInfo": "foot of the page", "AXLandmarkBanner": "top of the page",
        "AXLandmarkComplementary": "beside the text", "AXLandmarkSearch": "search", "AXApplicationDialog": "dialog",
    ]
    static let aroundNote = "--- around the main part ---"
    private static let aroundLimit = 1_500
    private static let fieldLimit = ListLimits.valueCharacters
    /// Chromium's own words for a picture that has none.
    private static let noDescription = "To get missing image descriptions"

    private let base: URL?
    private let withAddresses: Bool
    /// For what is around the main part: short, and without addresses.
    private let isQuiet: Bool
    private(set) var lines: [String] = []
    private var line = ""
    private var depth = 0
    private var isCode = false
    private var hasMain = false
    /// Each address is written once.
    private var seen: Set<String> = []

    private init(base: URL?, withAddresses: Bool, isQuiet: Bool = false, seen: Set<String> = []) {
        (self.base, self.withAddresses, self.isQuiet, self.seen) = (base, withAddresses, isQuiet, seen)
    }

    static func lines(of page: PageNode, withAddresses: Bool = true) -> [String] {
        var writer = PageWriter(base: URL(string: page.address), withAddresses: withAddresses)
        let mains = page.all(mainPart)
        if mains.count == 1 {
            writer.blocks(mains[0])
            writer.hasMain = true
            if !writer.lines.isEmpty { writer.lines.append(aroundNote) }
        }
        writer.blocks(page)
        return writer.lines.last == aroundNote ? writer.lines.dropLast() : writer.lines
    }

    // MARK: - Lines

    private mutating func endLine() {
        let text = isCode ? line.trimmingCharacters(in: .newlines) : line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        line = ""
        guard !text.isEmpty else { return }
        lines += isCode ? ["```", text, "```"] : [text]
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

    private mutating func blocks(_ node: PageNode) {
        node.children.forEach { write($0) }
        endLine()
    }

    /// All of it on one line, for a heading, a link or a cell.
    private mutating func oneLine(_ node: PageNode, isQuiet quiet: Bool = false) -> String {
        let quiet = quiet || isQuiet
        var writer = PageWriter(base: base, withAddresses: withAddresses, isQuiet: quiet, seen: seen)
        writer.blocks(node)
        seen = writer.seen
        return writer.lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: quiet ? " · " : " / ")
    }

    // MARK: - Elements

    private mutating func write(_ node: PageNode) {
        switch node.role {
        case "AXStaticText": put(node.text)
        case "AXListMarker", "AXColumn": break
        case "AXLink": link(node)
        case "AXHeading": heading(node)
        case "AXTable": table(node)
        case "AXList" where !["AXDescriptionList", "AXDefinitionList"].contains(node.kind): list(node)
        case "AXImage": if !node.name.isEmpty, !isQuiet, !node.name.hasPrefix(Self.noDescription) { put("![\(node.name)]") }
        case "AXButton", "AXTextField", "AXTextArea", "AXComboBox", "AXPopUpButton", "AXCheckBox", "AXRadioButton": control(node)
        default: group(node)
        }
    }

    private mutating func link(_ node: PageNode) {
        let words = node.children.isEmpty ? node.name : oneLine(node)
        guard !words.isEmpty else { return }
        guard !isQuiet else { return put(words) }
        let address = withAddresses ? PageAddress.short(node.address, from: base) : nil
        put(address.flatMap { seen.insert(node.address).inserted ? "[\(words)](\($0))" : nil } ?? "[\(words)]")
    }

    private mutating func heading(_ node: PageNode) {
        let words = node.children.isEmpty ? node.name : oneLine(node)
        endLine()
        guard !words.isEmpty else { return }
        // Chromium only knows the level for a screen reader.
        let level = min(max(Int(node.text) ?? 2, 1), 6)
        lines.append(isQuiet ? words : String(repeating: "#", count: level) + " " + words)
    }

    private mutating func control(_ node: PageNode) {
        let name = node.name.isEmpty ? "" : " " + node.name
        let holds = node.text.isEmpty ? "" : ": " + ElementListText.oneLine(node.text, limit: Self.fieldLimit)
        switch node.role {
        case "AXButton":
            let words = node.name.isEmpty ? oneLine(node) : node.name
            if !words.isEmpty { put(isQuiet ? words : "[button \(words)]") }
        case "AXPopUpButton": put("[choice\(name)\(holds)]")
        // Chromium does not say whether it is on.
        case "AXCheckBox", "AXRadioButton": put("[choice\(name)\(["1": ", on", "0": ", off"][node.text] ?? "")]")
        case "AXTextArea": put("[text\(name)\(node.text.isEmpty ? "" : ": " + node.text)]")
        default: put(ElementKind.isPassword(role: node.role, subrole: node.kind) ? "[password field]" : "[field\(name)\(holds)]")
        }
    }

    private mutating func group(_ node: PageNode) {
        if Self.inline.contains(node.kind) {
            if node.kind == Self.superscript { line += "^" }
            return node.children.forEach { write($0) }
        }
        endLine()
        if hasMain, node.kind == Self.mainPart { return }
        if let place = Self.around[node.kind], !node.isDialog || hasMain {
            let words = oneLine(node, isQuiet: true), name = node.name.isEmpty ? "" : " \"\(node.name)\""
            guard !words.isEmpty else { return }
            return lines.append("(\(place)\(name)) " + (words.count > Self.aroundLimit ? words.prefix(Self.aroundLimit) + "…" : words))
        }
        if node.role == "AXWebArea" { lines.append("(frame \(node.name))") }
        isCode = node.isCode(within: Self.inline)
        blocks(node)
        isCode = false
    }

    // MARK: - Lists and tables

    private mutating func list(_ node: PageNode) {
        endLine()
        depth += 1
        for item in node.children {
            let mark = item.children.first { $0.role == "AXListMarker" }?.text.trimmingCharacters(in: .whitespaces) ?? ""
            let start = lines.count
            item.children.isEmpty ? write(item) : blocks(item)
            endLine()
            guard !isQuiet, lines.count > start, !lines[start].hasPrefix("  ") else { continue }
            let sign = mark.contains(where: \.isNumber) ? mark : "-"
            lines[start] = String(repeating: "  ", count: depth - 1) + sign + " " + lines[start]
        }
        depth -= 1
    }

    private mutating func table(_ node: PageNode) {
        endLine()
        if !node.name.isEmpty { lines.append("Table: " + node.name) }
        var isFirst = true
        for row in node.children where row.role == "AXRow" {
            let cells = cells(of: row)
            guard !cells.isEmpty else { continue }
            lines.append("| " + cells.joined(separator: " | ") + " |")
            if isFirst { lines.append("|" + String(repeating: "---|", count: cells.count)) }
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

/// What of a text can be seen. Whole sentences can be written with signs that show nothing, and nobody would notice an order in them.
enum PageSigns {
    static func visible(_ text: String) -> String {
        guard text.utf8.contains(where: { $0 >= 0x80 || $0 < 0x20 || $0 == 0x7F }) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            // WebKit's sign for a picture in its plain text is no letter either.
            guard scalar != "\u{FFFC}" else { return false }
            return scalar == "\n" || scalar == "\t" || ElementListText.isVisible(scalar) || ElementListText.joiners.contains(scalar)
        }))
    }
}
