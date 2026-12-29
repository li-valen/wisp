import LiveWatchCore

extension Reflex {
    private static let longestShown = 30.0, taking = 0.5, again = 0.5

    /// Keeps what is shown for a moment, types it once it has gone, and goes on, round after round.
    func recall(in area: PixelRect) throws {
        (goesOnByItself, readsOn) = (true, true)
        let start = newest
        if try go(in: area) { _ = try shown() }
        var typed = "", last: (shown: ColorPicture, asked: ColorPicture)?
        rounds: while true {
            let shown: (text: String, look: ColorPicture.Patch, picture: ColorPicture) = try wait(patience: (4, 4)) { picture in
                if isPageAhead { return nil }
                let picture = try still(picture, 0.012)
                if try goesOn(in: picture) != .none { _ = try shown(); return nil }
                let lines = words.lines(picture, in: area)
                if actions > 1, lines.contains(where: { Self.beginsAnew($0.text) }) { throw Over(end: .quiet) }
                // What leads on comes first: "Right" is large as well, and nothing to keep.
                if lines.contains(where: leadsOnHere) { if try readOnward(in: picture, area) == .pressed { _ = try shown() }; return nil }
                // How large something is written can only be seen: the page names the whole box around it, and a paragraph has a large one.
                let written = words.isExact(.lines) ? parts.reader.lines(picture, in: area) : lines
                // A single digit is no line to the recognizer.
                let single = parts.reader.numbers(picture, in: area).filter { number in !written.contains { $0.box.containsMiddle(of: number.box) } }
                // It still asks for the last one, and the letters are coming in: there are words that were not there beside the number.
                if let last, lines.contains(where: { let look = picture.patch($0.box); return last.asked.shows(look) && !last.shown.shows(look) }) { return nil }
                // Whatever stood there before is a part of the page, however large it is, and what comes in slowly is not there yet.
                let new = (written + single).filter { line in WordBoxes.canBeSeen(picture, in: line.box) && [start, last?.asked].allSatisfy { $0.map { LookFinder.hasChanged(picture, $0, in: line.box) } ?? true } }
                guard let largest = Self.largest(new).map({ Self.exact($0, in: lines) }) else { return nil }
                if !typed.isEmpty, now - lastAct < Self.taking, largest.text.contains(typed) { return nil }
                return (largest.text, picture.patch(largest.box), picture)
            }
            var picture = newest, shownLast = shown.picture  // something else may have come up beside it meanwhile
            let limit = now + Self.longestShown
            var read = now, look = shown.look
            while try isThere(shown.text, &look, in: picture) {
                shownLast = picture
                // Something larger may have come in slowly, or a button that leads on. Then this was not it.
                if now - read > Self.again {
                    let lines = parts.reader.lines(picture, in: area)
                    if lines.contains(where: leadsOnHere) || lines.contains(where: { $0.box.height * 10 > look.box.height * 15 }) { continue rounds }
                    read = now
                }
                if let next = try next(after: picture, until: limit) { picture = next } else { throw Over(end: .quiet) }
            }
            last = (shownLast, try still(picture))
            try type(shown.text + "\n")
            typed = shown.text
        }
    }

    /// Whether the text still stands there. One that comes in slowly looks different from picture to picture, and has not gone by that.
    private func isThere(_ text: String, _ look: inout ColorPicture.Patch, in picture: ColorPicture) throws -> Bool {
        if picture.shows(look) { return true }
        guard WordBoxes.canBeSeen(picture, in: look.box), let place = look.box.padded(by: look.box.height / 2).intersection(area) else { return false }
        let letters = { (text: String) in text.filter { !$0.isWhitespace } }
        guard letters(parts.reader.lines(picture, in: place).map(\.text).joined()) == letters(text) else { return false }
        look = picture.patch(look.box)
        return true
    }

    /// As the page spells it, if it is about the same text.
    private static func exact(_ seen: SeenWords, in lines: [SeenWords]) -> SeenWords {
        let letters = { (text: String) in text.filter { !$0.isWhitespace }.count }
        let line = lines.first { $0.box.containsMiddle(of: seen.box) && letters($0.text) == letters(seen.text) }
        return line.map { SeenWords($0.text, seen.box) } ?? seen
    }

    /// What is written largest, also over several lines.
    private static func largest(_ lines: [SeenWords]) -> SeenWords? {
        guard let most = lines.map(\.box.height).max() else { return nil }
        let all = lines.filter { $0.box.height * 10 > most * 7 }
        guard let first = all.first else { return nil }
        let line = line(of: all), digits = line.filter { !$0.isWhitespace }
        // A long number may be written in groups.
        return SeenWords(!digits.isEmpty && digits.allSatisfy(\.isNumber) ? digits : line, all.dropFirst().reduce(first.box) { $0.union($1.box) })
    }
}
