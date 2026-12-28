/// Something that Wisp says by itself, beside the companion.
struct CompanionNote: Equatable {
    /// What is left of one that stays. Small, because it hangs over what they write.
    static let sign = "Waiting"

    let words: String
    /// Whether it goes on being true until somebody takes it back, as while Wisp waits for the person. All others go once they could be read.
    var stays = false

    /// "Volume 40%" is read in a moment. Whatever is longer says why something did not work, or where something is, and comes along if the companion flies on.
    var takesTime: Bool { words.count > Self.glance }
    private static let glance = 20

    /// In seconds.
    var readingTime: Double { min(max(1.5 + Double(words.count) * 0.06, 3), 9) }
    var afterReading: String? { stays ? Self.sign : nil }
}
