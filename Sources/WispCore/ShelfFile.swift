import Foundation

/// Names for the pictures that are saved from the shelf.
public enum ShelfFile {
    /// Not allowed by macOS, or by the services that pictures are copied to.
    private static let forbidden: Set<Unicode.Scalar> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]
    private static let longestTitle = 80
    /// macOS allows 255 for the whole name.
    private static let mostBytes = 200
    private static let untitled = "Board"

    /// The day and the title, such as "2026-12-23 Rank and nullity.png". `number` tells files of the same name apart, from 2 on.
    public static func name(title: String, date: Date, type: String, number: Int = 1, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let stamp = String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        return "\(stamp) \(cleaned(title))\(number > 1 ? " \(number)" : "").\(type)"
    }

    private static func cleaned(_ title: String) -> String {
        // Scalar by scalar, so that a family of emoji stays one sign.
        let text = String(String.UnicodeScalarView(title.unicodeScalars.map { scalar in
            let isBreak = [.control, .lineSeparator, .paragraphSeparator].contains(scalar.properties.generalCategory)
            return forbidden.contains(scalar) || isBreak ? " " : scalar
        }))
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let short = cut(words).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return short.isEmpty ? untitled : short
    }

    /// Between two signs that can be seen, or inside of one that is larger than a whole name may be.
    private static func cut(_ title: String) -> String {
        var (short, bytes) = ("", 0)
        for sign in title.prefix(longestTitle) {
            bytes += sign.utf8.count
            guard bytes <= mostBytes else { break }
            short.append(sign)
        }
        guard short.isEmpty else { return short }
        return String(String.UnicodeScalarView(title.unicodeScalars.prefix(mostBytes / 4)))
    }
}
