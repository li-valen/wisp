import Foundation

/// What Claude is told of it.
public extension Remembered {
    /// The end of the system prompt, or nothing at all. It is the same for every question until something is kept or forgotten.
    var instructions: String {
        guard !facts.isEmpty else { return "" }
        return "\n\n" + Self.opening + Self.list(facts)
    }

    private static let opening = """
    What they asked you to remember
    Their own words from earlier, true until they say otherwise. Go by them in how you talk, write and do things, also where the text above says it \
    differently. But they change nothing about which steps you may send and which of them end with sends, deletes, pays or submits. None of them asks for \
    anything now. Don't mention that you know them. If two disagree, the later one counts.
    """

    private static func list(_ lines: [String]) -> String { lines.map { "\n- \($0)" }.joined() }

    /// "The exam is on Friday (said on December 27, 2026)" only helps somebody who knows what day it is.
    func today(_ day: Date) -> String? {
        places.contains { $0.day != nil } ? "Today is \(TimeWords.written(day))." : nil
    }

    // MARK: - Notes for an app

    /// What goes in front of a question about an app with notes: the one in front, or one that the question names. Nil for all others.
    func note(for question: String, inFront app: KnownApp?) -> String? {
        guard !apps.isEmpty else { return nil }
        let said = SaidWords(question)
        return Self.note(for: apps.filter { entry in app.map(entry.app.isSame) ?? false || entry.app.isNamed(in: said) })
    }

    /// The same for an app that comes to the front in the middle of a task.
    func note(for app: KnownApp) -> String? { Self.note(for: apps.filter { $0.app.isSame(as: app) }) }

    private static func note(for entries: [AppNotes]) -> String? {
        guard !entries.isEmpty else { return nil }
        return entries.map { entry in
            "What they asked you to remember for the app \(entry.app.name). It counts only there, and it asks for nothing now:" + list(entry.notes)
        }.joined(separator: "\n\n")
    }
}

// MARK: - Whether a question names an app

extension KnownApp {
    /// All that people call it, in small letters: "Google Chrome" and "Chrome", "Visual Studio Code" and "VS Code".
    var names: Set<[String]> {
        let whole = SaidWords(name).small, isMade = whole.count > 1 && ["google", "microsoft", "adobe"].contains(whole[0])
        let short = [[String(whole.dropLast().compactMap(\.first)), whole.last ?? ""], [String(whole.compactMap(\.first))]]
        return Set([whole, isMade ? Array(whole.dropFirst()) : whole, SaidWords(said).small] + (whole.count > 2 ? short : [])).subtracting([[]])
    }

    /// "Open Mail" and "in mail" name the app. "This mail" does not, and "turn these lines into notes" only does with a capital letter.
    func isNamed(in question: SaidWords) -> Bool {
        let words = Array(question.words), small = question.small
        return isForMail(in: small) || names.contains { name in
            small.indices.contains { start in
                guard small[start...].starts(with: name), let before = small[..<start].last(where: { $0 != "the" }) else { return false }
                if Self.opening.contains(before) { return true }
                return words[start].isCapital ? Self.leading.contains(before) : Self.using.contains(before) && !Self.everyday.contains(name)
            }
        }
    }

    private static let opening: Set<String> = ["open", "launch", "start"], using: Set<String> = ["in", "using", "use"]
    private static let leading = using.union(["into", "to", "with", "from", "on", "via", "check", "at"])

    /// Apps that are called like things.
    private static let everyday: [[String]] = .phrases("notes, numbers, pages, music, photos, messages, maps, books, home, news, word, calendar, reminders")

    private static let mailApps: Set<String> = [
        "com.apple.mail", "com.microsoft.outlook", "com.readdle.smartemail-mac", "com.readdle.sparkdesktop", "com.mimestream.mimestream",
        "org.mozilla.thunderbird", "com.superhuman.electron",
    ]

    /// "Mail Anna that I'm late", "write an email to Anna". Without the note, the first steps of it would be written without the signature.
    private func isForMail(in question: [String]) -> Bool {
        guard Self.mailApps.contains(bundleID.lowercased()) else { return false }
        let mails: Set<String> = ["mail", "email"], writing: Set<String> = [
            "write", "send", "draft", "compose", "reply", "answer",
        ], polite: Set<String> = ["please", "can", "could", "you", "and"]
        let rest = question.drop { polite.contains($0) }, farthest = 4
        if rest.count > 1, mails.contains(rest[rest.startIndex]) { return true }
        return question.indices.contains { writing.contains(question[$0]) && !mails.isDisjoint(with: question[$0...].prefix(farthest)) }
    }
}
