/// Compares what Claude has read on a board with the picture, cell by cell.
struct SeeCheck {
    let names: [String], looks: [CellLook]
    private let book: LookBook

    /// So close two looks are the same thing for certain, and so close they may be.
    private static let same = 0.015, alike = 0.1

    init(names: [String], looks: [CellLook], isPainted: Bool) {
        (self.names, self.looks) = (names, looks)
        book = LookBook(zip(names, looks).map { LookBook.Entry(name: $0, look: $1) }, isPainted: isPainted)
    }

    /// - Parameter read: What the recognizer reads in these cells.
    /// - Returns: The names as they have to be, and whether the recognizer reads what Claude reads.
    func names(_ grid: BoardGrid, _ read: ([Int]) -> [String?]) throws -> (names: [String], isWritten: Bool) {
        // One for each name and look, or it would take a second.
        let firsts = looks.indices.reduce(into: [Int]()) { firsts, index in
            if !firsts.contains(where: { names[$0] == names[index] && book.distance(looks[$0], looks[index]) < Self.alike }) { firsts.append(index) }
        }
        let suspects = looks.indices.compactMap { index in other(for: index).map { (index: index, other: $0) } }
        let asked = Array(Set(firsts + suspects.map(\.index))).sorted(), texts = Dictionary(uniqueKeysWithValues: zip(asked, read(asked)))
        let isWritten = isWritten(firsts, texts)
        var final = names
        for (index, other) in suspects {
            let text = isWritten ? spelled(texts[index] ?? nil) : nil
            // Its own name has nothing else on its side: neither another cell nor the recognizer.
            if text == names[index] { continue }
            guard text == other || text == nil && count(of: other, like: index) > 1 else {
                throw unclear(index, "\(names[index]), and it looks like \(other)\(text.map { " and reads like \($0)" } ?? "")", grid)
            }
            final[index] = other
        }
        guard isWritten else { return (final, false) }
        // Something stands there, and Claude has taken the cell for an empty one.
        for index in firsts where final[index] == "." && looks[index].ink >= 6 {
            guard let text = spelled(texts[index] ?? nil), text != "." else { continue }
            for one in looks.indices where final[one] == "." && book.distance(looks[one], looks[index]) < Self.alike { final[one] = text }
        }
        for index in firsts where final[index] == names[index] {
            guard let text = spelled(texts[index] ?? nil), text != names[index], !suspects.contains(where: { $0.index == index }) else { continue }
            // Others that look the same have that name as well. Or it is a piece, where the recognizer sees a letter in it.
            if count(of: names[index], like: index) > 1 || !names[index].contains(where: { $0.isLetter || $0.isNumber }) && looks[index].ink >= 6 && names[index] != "." { continue }
            throw unclear(index, "\(names[index]), and it reads like \(text)", grid)
        }
        return (final, true)
    }

    /// The name of other cells that this one looks like, if it does not look like those of its own name.
    private func other(for index: Int) -> String? {
        var (own, nearest): (Double, (name: String, distance: Double)?) = (.infinity, nil)
        for one in looks.indices where one != index {
            let distance = book.distance(looks[index], looks[one])
            if names[one] == names[index] { own = min(own, distance) } else if distance < nearest?.distance ?? Self.alike { nearest = (names[one], distance) }
        }
        guard let nearest else { return nil }
        return nearest.distance < (own.isFinite ? min(Self.alike, own / 4) : Self.same) ? nearest.name : nil
    }

    private func count(of name: String, like index: Int) -> Int {
        looks.indices.filter { names[$0] == name && book.distance(looks[$0], looks[index]) < Self.alike }.count
    }

    /// Whether the recognizer sees what Claude sees in most of them. It finds a letter in many a piece as well.
    private func isWritten(_ firsts: [Int], _ texts: [Int: String?]) -> Bool {
        let pairs = firsts.compactMap { index -> Bool? in
            let text = texts[index] ?? nil, isText = names[index].contains { $0.isLetter || $0.isNumber }
            guard isText || !(text ?? "").isEmpty else { return nil }
            return spelled(text) == names[index]
        }
        return pairs.filter { $0 }.count * 10 >= pairs.count * 6
    }

    /// As Claude would write it. Nil for nothing that can be read, and "." for a cell with nothing in it.
    private func spelled(_ text: String?) -> String? {
        guard let text else { return nil }
        if text.isEmpty { return "." }
        return names.first { $0.lowercased() == text.lowercased() } ?? text
    }

    private func unclear(_ index: Int, _ what: String, _ grid: BoardGrid) -> BoardReader.Unclear {
        let cell = grid.cells[index]
        return BoardReader.Unclear(words: "See has in row \(cell.row + 1), column \(cell.column + 1) \(what). Look closely at it.")
    }
}
