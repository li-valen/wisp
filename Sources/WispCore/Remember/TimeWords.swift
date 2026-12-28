import Foundation

/// What a sentence says about when. "My deadline is tomorrow" is wrong the day after, and "the exam is on Friday" means nothing without the day
/// on which it was said.
enum TimeWords {
    // Without May, which mostly is another word.
    static let weekdays: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    static let months: Set<String> = [
        "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december",
    ]
    static let dayNames = weekdays.union(months)
    static let periods: Set<String> = [
        "week", "weekend", "month", "year", "semester", "term", "quarter", "summer", "winter", "spring", "fall", "autumn",
    ]

    private static let days: Set<String> = ["today", "tonight", "tomorrow", "yesterday", "today's", "tonight's", "tomorrow's", "currently"]
    private static let moments: [[String]] = .phrases("right now, for now, just now, at the moment, this morning, this afternoon, this evening")
    private static let numbers: Set<String> = [
        "a", "an", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "fifteen", "twenty", "thirty",
        "forty", "fifty", "sixty", "half", "few", "couple", "of", "noon", "midnight",
    ]
    private static let short: Set<String> = ["second", "seconds", "minute", "minutes", "hour", "hours", "moment", "while", "bit"]
    private static let long: Set<String> = ["day", "days", "week", "weeks", "month", "months", "year", "years"]
    /// What happens once, and at nine only means today.
    private static let once: Set<String> = [
        "flight", "train", "bus", "meeting", "appointment", "interview", "exam", "test", "deadline", "dinner", "lunch", "call", "date", "movie",
    ]

    static func isNumber(_ word: String) -> Bool { numbers.contains(word) || word.first?.isNumber ?? false }

    private static let habits: Set<String> = ["every", "each", "per", "daily", "weekly", "always", "usually", "often"]
    private static let beforeAmount: Set<String> = ["in", "have", "got", "only", "just", "about", "within", "another"]
    private static let near: Set<String> = ["next", "last", "this", "coming", "past"]
    private static let loose: Set<String> = ["yet", "recently", "lately", "ago"]

    /// "Every day at nine", "on Fridays".
    private static func isHabit(_ words: [String]) -> Bool {
        words.contains { habits.contains($0) || ($0.hasSuffix("s") && weekdays.contains(String($0.dropLast()))) }
    }

    private static func hasDay(_ words: [String]) -> Bool { !dayNames.isDisjoint(with: words) }

    /// Only true now or today. Claude has it in the conversation, and that is long enough.
    static func isOnlyForNow(_ words: [String]) -> Bool {
        if !days.isDisjoint(with: words) || words.hasAny(of: moments) { return true }
        guard !isHabit(words) else { return false }
        return words.indices.contains { index in
            if short.contains(words[index]) {
                let before = words[..<index], amount = before.reversed().prefix(while: isNumber).count
                if amount > 0 { return beforeAmount.contains(before.dropLast(amount).last ?? "") }
            }
            return isNumber(words[index]) && index > 0 && ["at", "by"].contains(words[index - 1]) && !once.isDisjoint(with: words) && !hasDay(words)
        }
    }

    /// Good for longer, but only together with the day on which it was said.
    static func needsDay(_ words: [String]) -> Bool {
        words.indices.contains { index in
            let word = words[index], before = index > 0 ? words[index - 1] : ""
            if loose.contains(word) || (word == "soon" && before != "as") { return true }
            if weekdays.contains(word) { return !isHabit(words) }
            if near.contains(before), periods.contains(word) || months.contains(word) { return true }
            guard long.contains(word) else { return false }
            let amount = words[..<index].reversed().prefix(while: isNumber).count
            return amount > 0 && ["in", "for"].contains(words[..<index].dropLast(amount).last) && !isHabit(words)
        }
    }

    // MARK: - The day behind it

    private static let opening = " (said on "

    /// "The exam is on Friday (said on December 27, 2026)", or the text as it is.
    static func dated(_ text: String, _ day: Date) -> String {
        needsDay(SaidWords(text).small) ? text + opening + written(day) + ")" : text
    }

    /// What was said, and on which day, if that stands behind it.
    static func parts(of text: String) -> (said: String, day: String?) {
        guard text.hasSuffix(")"), let start = text.range(of: opening, options: .backwards) else { return (text, nil) }
        return (String(text[..<start.lowerBound]), String(text[start.upperBound...].dropLast()))
    }

    /// In English like the rest of the instructions, whatever the Mac speaks.
    static func written(_ day: Date) -> String {
        day.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian)))
    }
}
