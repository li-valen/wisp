/// What somebody wants of the sound of the Mac. In percent.
public enum VolumeWish: Equatable, Sendable {
    case mute, unmute
    case to(Int)
    /// Less than 0 for quieter.
    case by(Int)

    /// "Louder". Two presses of the key are 12.5.
    static let step = 12

    var half: VolumeWish { if case let .by(change) = self { .by(change / 2) } else { self } }
}

/// How loud the Mac is. Nil for what the device that the sound comes out of does not have.
public struct SoundLevel: Equatable, Sendable {
    /// From 0 to 1.
    public let volume: Double?
    public let isMuted: Bool?
    /// For "unmute" when the volume is at 0 and nobody knows what it was before.
    static let audible = 0.3

    public init(volume: Double?, isMuted: Bool?) { (self.volume, self.isMuted) = (volume, isMuted) }

    /// What is shown about it.
    public var words: String {
        if isMuted == true { return "Muted" }
        return volume.map { "Volume \(Int(($0 * 100).rounded()))%" } ?? "Sound on"
    }
}

extension VolumeWish {
    /// Nil if the device cannot do it. Whoever wants it louder wants to hear something, so that also turns the sound on.
    /// - Parameter earlier: How loud it was before Wisp has turned it to 0.
    public func applied(to now: SoundLevel, before earlier: Double? = nil) -> SoundLevel? {
        switch self {
        case .mute:
            if now.isMuted != nil { return SoundLevel(volume: now.volume, isMuted: true) }
            return now.volume.map { _ in SoundLevel(volume: 0, isMuted: nil) }
        case .unmute:
            guard now.volume != nil || now.isMuted != nil else { return nil }
            return SoundLevel(volume: now.volume.map { $0 > 0 ? $0 : earlier ?? SoundLevel.audible }, isMuted: now.isMuted.map { _ in false })
        case let .to(percent):
            guard let volume = now.volume else { return percent == 0 && now.isMuted != nil ? SoundLevel(volume: nil, isMuted: true) : nil }
            return now.at(Double(percent) / 100, isLouder: percent > 0, than: volume)
        case let .by(change):
            guard let volume = now.volume else { return nil }
            return now.at(volume + Double(change) / 100, isLouder: change > 0, than: volume)
        }
    }
}

private extension SoundLevel {
    func at(_ new: Double, isLouder: Bool, than volume: Double) -> SoundLevel {
        // 0.5 and 0.12 are 0.62, and not a little more.
        SoundLevel(volume: (min(max(new, 0), 1) * 1_000).rounded() / 1_000, isMuted: isMuted.map { $0 && !isLouder })
    }
}

/// "Mute", "volume up a bit", "volume 40": whole sentences about the sound of the Mac.
public enum VolumeWords {
    public static func wish(in sentence: String) -> VolumeWish? {
        guard let words = InstantWords.plainWords(in: sentence) else { return nil }
        for rule in rules {
            var reader = PhraseReader(InstantWords.ending(words))
            if let wish = rule(&reader), reader.isAtEnd { return wish }
        }
        return nil
    }

    /// Whether one can begin with this word.
    static func mayBegin(with word: String) -> Bool { firstWords.contains(word) || Int(word) != nil }

    private static let firstWords = fixed.firstWords.union(half.firstWords).union(volume.firstWords).union(verbs.firstWords).union(comparisons.firstWords)
        .union(makeIt.firstWords).union(small.firstWords).union(large.firstWords).union(tens.firstWords).union(InstantLists.numbers.firstWords)

    /// Whether a sentence that is still being said is one, or can become one with more words.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        guard let words = InstantWords.plainWords(in: soFar) else { return false }
        if InstantLists.before.goOn(after: words) || wish(in: soFar) != nil || InstantWords.isPolitelyEnding(words, after: { wish(in: $0.joined(separator: " ")) != nil }) { return true }
        return rules.contains { rule in
            var reader = PhraseReader(words)
            _ = rule(&reader)
            return reader.mayGoOn
        }
    }

    /// Whether it says that it is about the sound. "Turn it down" with a ring around an invitation does not.
    public static func namesSound(_ sentence: String) -> Bool { !sounds.isDisjoint(with: InstantWords.plain(sentence)) }
    private static let sounds: Set<String> = ["volume", "sound", "audio", "mute", "unmute", "speaker", "speakers"]

    /// "Make it softer", "make that a bit louder": also said about a text.
    public static func isAboutIt(_ sentence: String) -> Bool { its.next(in: InstantWords.beginning(InstantWords.plain(sentence))) != nil }
    private static let its = Phrases("make it|this|that")

    // MARK: - The phrases

    private typealias Rule = @Sendable (inout PhraseReader) -> VolumeWish?
    private static let rules: [Rule] = [whole, setTo, change, percentFirst]

    private static let fixed = Phrases<VolumeWish>([
        ("mute", .mute), ("mute the|my sound|volume|audio|mac|computer|speakers|speaker", .mute), ("turn|switch off the? sound|volume|audio", .mute), ("turn|switch the sound|volume|audio off", .mute),
        ("sound|volume|audio off", .mute), ("unmute", .unmute), ("unmute the|my sound|volume|audio|mac|computer|speakers|speaker", .unmute), ("turn|switch on the? sound|audio", .unmute),
        ("turn|switch the sound|audio back? on", .unmute), ("sound|audio back? on", .unmute), ("full|max|maximum|half volume", .to(100)), ("volume to? the? max|maximum", .to(100)), ("volume to? half", .to(50)),
        ("turn it all the way up", .to(100)), ("turn it all the way down", .to(0)), ("turn? the? volume|sound all the way up", .to(100)), ("turn? the? volume|sound all the way down", .to(0)),
    ])
    private static let half = Phrases("half volume")
    private static let volume = Phrases("the? volume", "turn|put|set|make the volume|sound", "turn it")
    private static let ways = Phrases<Int>([("up", 1), ("down", -1)])
    private static let verbs = Phrases<Int>([
        ("turn up the? volume|sound", 1), ("turn down the? volume|sound", -1), ("raise|increase the? volume|sound", 1), ("lower|decrease|reduce the? volume|sound", -1),
    ])
    private static let comparisons = Phrases<Int>([("louder", 1), ("quieter", -1)])
    /// Alone it can be about anything that somebody has written.
    private static let softer = Phrases<Int>([("softer", -1)])
    private static let makeIt = Phrases("make it|this|that", "make the sound|volume", "turn it")
    private static let to = Phrases("to", "at"), by = Phrases("by"), percent = Phrases("percent|points|point")
    private static let small = Phrases("a? little|tiny? bit", "a little", "slightly", "a? bit"), large = Phrases("a lot", "much", "way", "far")
    private static let tens = Phrases<Int>([
        ("zero", 0), ("eleven", 11), ("twelve", 12), ("thirty", 30), ("forty", 40), ("fifty", 50), ("sixty", 60), ("seventy", 70), ("eighty", 80), ("ninety", 90), ("hundred", 100), ("a|one hundred", 100),
    ])

    @Sendable private static func whole(_ reader: inout PhraseReader) -> VolumeWish? {
        if reader.take(half) != nil { return .to(50) }
        return reader.take(fixed)
    }

    /// "Volume 40", "set the volume to 40 percent", "turn it down to 15".
    @Sendable private static func setTo(_ reader: inout PhraseReader) -> VolumeWish? {
        guard reader.take(volume) != nil else { return nil }
        let isWaySaid = reader.take(ways) != nil, isToSaid = reader.take(to) != nil
        guard isToSaid || !isWaySaid, let number = number(&reader) else { return nil }
        _ = reader.take(percent)
        return .to(number)
    }

    /// "40 percent volume".
    @Sendable private static func percentFirst(_ reader: inout PhraseReader) -> VolumeWish? {
        guard let number = number(&reader), reader.take(percent) != nil, reader.take(volume) != nil else { return nil }
        return .to(number)
    }

    /// "Volume up a bit", "turn down the volume", "a lot louder".
    @Sendable private static func change(_ reader: inout PhraseReader) -> VolumeWish? {
        if let way = reader.take(verbs) { return .by(way * amount(&reader)) }
        let start = reader
        if reader.take(volume) != nil, let way = reader.take(ways) { return .by(way * amount(&reader)) }
        reader.goBack(to: start)
        let isIt = reader.take(makeIt) != nil, before = size(&reader)
        guard let way = reader.take(comparisons) ?? (isIt ? reader.take(softer) : nil) else { return nil }
        return .by(way * (before ?? size(&reader) ?? VolumeWish.step))
    }

    /// One step if nothing is said.
    private static func amount(_ reader: inout PhraseReader) -> Int {
        if let size = size(&reader) { return size }
        let start = reader
        if reader.take(by) != nil, let number = number(&reader) {
            _ = reader.take(percent)
            return number
        }
        reader.goBack(to: start)
        return VolumeWish.step
    }

    private static func size(_ reader: inout PhraseReader) -> Int? {
        if reader.take(small) != nil { return VolumeWish.step / 2 }
        return reader.take(large) != nil ? VolumeWish.step * 2 : nil
    }

    /// Up to 100, also in words.
    private static func number(_ reader: inout PhraseReader) -> Int? {
        let start = reader
        let first = reader.takeDigits() ?? reader.take(tens) ?? reader.take(InstantLists.numbers)
        guard let first else { return nil }
        let isTens = first % 10 == 0 && (20 ... 90).contains(first)
        let ones = isTens ? reader.take(InstantLists.numbers) : nil
        guard let ones, ones < 10 else {
            if ones != nil { reader.goBack(to: start) }
            return ones == nil && (0 ... 100).contains(first) ? first : nil
        }
        return first + ones
    }
}
