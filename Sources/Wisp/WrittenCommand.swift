/// `@text` and `@code` are also words that people say about programs. Behind other words they only count with the string that belongs to them.
enum WrittenCommand {
    private static let names: Set<String> = ["text", "code"]

    /// Whether a string comes next, with or without a number in front of it. True for every other command, and nil as long as that is not
    /// known.
    static func isFollowedByString(_ name: String, _ rest: ArraySlice<Unicode.Scalar>) -> Bool? {
        guard names.contains(name) else { return true }
        func isBlank(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\t" }
        let number = rest.drop(while: isBlank)
        let string = number.drop { ("0" ... "9").contains($0) }.drop(while: isBlank)
        return string.first.map { $0 == "\"" }
    }
}
