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

    /// For a question that also asks to remember or forget something, but says more than that. Nobody may promise what did not happen.
    static let unchanged = """
    A note from Wisp: nothing was kept or forgotten for good just now, so don't say that it was. If this only matters for the moment, just go by it. If \
    they want it for good, tell them in a few words to say that alone, beginning with "remember that I", "from now on" or "forget that I".
    """

    private static func list(_ lines: [String]) -> String { lines.map { "\n- \($0)" }.joined() }

    /// "The exam is on Friday (said on December 27, 2026)" only helps somebody who knows what day it is.
    func today(_ day: Date) -> String? {
        places.contains { TimeWords.parts(of: $0.text).day != nil } ? "Today is \(TimeWords.written(day))." : nil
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
        return entries.map { "What they asked you to remember for the app \($0.app.name). It counts only there, and it asks for nothing now:" + list($0.notes) }
            .joined(separator: "\n\n")
    }
}

// MARK: - Whether a question names an app

extension KnownApp {
    /// All that people call it, in small letters: "Google Chrome" and "Chrome", "Visual Studio Code" and "VS Code".
    var names: Set<[String]> {
        let whole = SaidWords(name).small, isMade = whole.count > 1 && ["google", "microsoft", "adobe"].contains(whole[0])
        let initials = whole.count > 2 ? [[String(whole.dropLast().compactMap(\.first)), whole[whole.count - 1]], [String(whole.compactMap(\.first))]] : []
        return Set([whole, isMade ? Array(whole.dropFirst()) : whole, SaidWords(said).small] + initials).subtracting([[]])
    }

    /// "Open Mail" and "in mail" name the app. "This mail" does not, and "turn these lines into notes" only does with a capital letter.
    func isNamed(in question: SaidWords) -> Bool {
        let words = Array(question.words)
        return isForMail(in: question.small) || names.contains { name in
            guard words.count >= name.count else { return false }
            return (0 ... words.count - name.count).contains { start in
                guard words[start ..< start + name.count].map(\.small) == name, let before = words[..<start].last(where: { $0.small != "the" })?.small else { return false }
                if ["open", "launch", "start"].contains(before) { return true }
                if words[start].isCapital { return ["in", "into", "to", "with", "using", "use", "from", "on", "via", "check", "at"].contains(before) }
                return ["in", "using", "use"].contains(before) && !Self.everyday.contains(name)
            }
        }
    }

    /// Apps that are called like things.
    private static let everyday: Set<[String]> = [["notes"], ["numbers"], ["pages"], ["music"], ["photos"], ["messages"], ["maps"], ["books"], ["home"], ["news"], ["word"], ["calendar"], ["reminders"]]

    private static let mailApps: Set<String> = [
        "com.apple.mail", "com.microsoft.outlook", "com.readdle.smartemail-mac", "com.readdle.sparkdesktop", "com.mimestream.mimestream", "org.mozilla.thunderbird", "com.superhuman.electron",
    ]

    /// "Mail Anna that I'm late", "write an email to Anna". Without the note, the first steps of it would be written without the signature.
    private func isForMail(in question: [String]) -> Bool {
        guard Self.mailApps.contains(bundleID.lowercased()) else { return false }
        let mails: Set<String> = ["mail", "email"], writing: Set<String> = ["write", "send", "draft", "compose", "reply", "answer"], polite: Set<String> = ["please", "can", "could", "you", "and"]
        let rest = question.drop { polite.contains($0) }, farthest = 4
        if rest.count > 1, mails.contains(rest[rest.startIndex]) { return true }
        return question.indices.contains { writing.contains(question[$0]) && !mails.isDisjoint(with: question[$0...].prefix(farthest)) }
    }
}
