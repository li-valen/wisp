/// Something that Wisp says by itself, beside the companion.
struct CompanionNote: Equatable {
    /// What is left of one that stays. Small, because it hangs over what they write.
    static let sign = "Waiting"

    let words: String
    /// Whether it goes on being true until somebody takes it back, as while Wisp waits for the person. All others go once they could be read.
    var stays = false

    /// In seconds.
    var readingTime: Double { min(max(1.5 + Double(words.count) * 0.06, 3), 9) }
    var afterReading: String? { stays ? Self.sign : nil }
}
