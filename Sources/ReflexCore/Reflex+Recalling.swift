import LiveWatchCore

extension Reflex {
    private static let longestShown = 30.0, taking = 0.5

    /// Keeps what is shown for a moment, types it once it has gone, and goes on, round after round.
    func recall(in area: PixelRect) throws {
        (goesOnByItself, readsOn) = (true, true)
        try go(in: area)
        var typed = "", last: (shown: ColorPicture, asked: ColorPicture)?
        while true {
            let shown: (text: String, look: ColorPicture.Patch, picture: ColorPicture) = try wait(patience: (4, 4)) { picture in
                if isPageAhead { return nil }
                let picture = try still(picture, 0.012)
                if try goesOn(in: picture) != .none { return nil }
                let lines = words.lines(picture, in: area)
                if actions > 1, lines.contains(where: { Self.beginsAnew($0.text) }) { throw Over(end: .quiet) }
                // What leads on comes first: "Right" is large as well, and nothing to keep.
                if lines.contains(where: { Self.leadsOn($0.text) }) { _ = try readOnward(in: picture, area); return nil }
                // A single digit is no line to the recognizer.
                let single = words.numbers(picture, in: area).filter { number in !lines.contains { $0.box.containsMiddle(of: number.box) } }
                // It still asks for the last one, and the letters are coming in: there are words that were not there beside the number.
                if let last, lines.contains(where: { let look = picture.patch($0.box); return last.asked.shows(look) && !last.shown.shows(look) }) { return nil }
                guard let largest = Self.largest(lines + single) else { return nil }
                if !typed.isEmpty, now - lastAct < Self.taking, largest.text.contains(typed) { return nil }
                return (largest.text, picture.patch(largest.box), picture)
            }
            var picture = newest
            let limit = now + Self.longestShown
            while picture.shows(shown.look) { if let next = try next(after: picture, until: limit) { picture = next } else { throw Over(end: .quiet) } }
            last = (shown.picture, try still(picture))
            try type(shown.text + "\n")
            typed = shown.text
        }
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
