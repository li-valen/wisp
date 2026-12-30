import Foundation
import WispCanvas
import WispCore

/// What the companion still has to draw, and which words each thing belongs to.
///
/// Claude writes an answer in two seconds, and saying it takes half a minute. So everything waits until the voice comes to its sentence, and
/// then the companion does one thing after the other. Places are counted in letters and digits: these stay the same however a voice cuts a
/// sentence, and blanks and commas do not.
struct PenQueue {
    struct Job: Equatable {
        enum Kind: Equatable {
            /// The mark at this place in its layer.
            case mark(UUID, Int)
            case point(PointTarget)
            /// Everything on the screens goes.
            case wipe
        }

        /// How much was said before it.
        var place: Int
        let kind: Kind
    }

    enum Step: Equatable {
        /// Nothing is due.
        case none
        /// The pen is still busy, or its label is still being read.
        case wait
        /// The voice is ahead, so what the pen does now has to end quickly.
        case hurry
        case begin(Job, Haste)
    }

    /// How much time there is for one thing. It is always drawn, however little that is.
    enum Haste {
        case none
        /// Nothing of the answer was seen yet, and they wait for it. The line itself is as calm as any.
        case first
        /// The voice has just begun its sentence, while the pen was still busy.
        case some
        /// The voice is past its sentence already.
        case most

        /// The longest flight there, and the longest stroke, in seconds.
        var flight: TimeInterval { [.none: 0.5, .first: 0.28, .some: 0.28, .most: 0.12][self] ?? 0.5 }
        var stroke: TimeInterval { [.none: 0.62, .first: 0.62, .some: 0.42, .most: 0.16][self] ?? 0.62 }
    }

    enum Pace {
        /// How long a label stands before the next thing that belongs to the same words.
        static let reading: TimeInterval = 0.75
        /// The same once the voice is done and many are left.
        static let quickReading: TimeInterval = 0.3
        /// How long a stroke may still take when the voice is ahead.
        static let hurry: TimeInterval = 0.24
        /// The same when the person begins to talk.
        static let stopping: TimeInterval = 0.12
    }

    /// All that was said so far, as Claude wrote it.
    private(set) var letters = 0
    /// Where the words after the last draw line began.
    private var stretch = 0
    private var isDrawnLast = false
    private(set) var waiting: [Job] = []
    /// The sentence of what was drawn last.
    private(set) var sentence = 0
    /// What was begun last, until it is taken back.
    private var latest: Job?
    /// When the stroke is done that is being drawn.
    private(set) var freeAt = Date.distantPast
    private var isHurried = false
    /// Whether what was drawn last has a label to read.
    private var hasLabel = true
    /// What was said after each place where something is drawn.
    private var stretches: [Int: String] = [:]
    /// No more words come for now.
    private var isOver = false
    /// What was said in between that is not Claude's: after how many letters, and how many.
    private var asides: [(place: Int, count: Int)] = []

    var isEmpty: Bool { waiting.isEmpty }
    /// Whether something was drawn after the last words. If no more come, it belongs to these.
    var hasDrawnLast: Bool { isDrawnLast && !isOver }

    mutating func says(_ words: String) {
        let count = words.letterCount
        guard count > 0 else { return }
        if isDrawnLast { (stretch, isDrawnLast) = (letters, false) }
        stretches[stretch, default: ""] += words
        isOver = false
        letters += count
    }

    /// The words that something at this place belongs to, once there is a whole sentence of them. Nil until then.
    func words(at place: Int) -> String? {
        let words = stretches[place] ?? ""
        return isOver || stretch > place || Self.hasSentence(words) ? words : nil
    }

    /// Whether one has ended. The point in "4.5" does not end it.
    private static func hasSentence(_ words: String) -> Bool {
        words.contains("\n") || zip(words, words.dropFirst()).contains { ".!?…".contains($0) && $1.isWhitespace }
    }

    /// It comes with the words that follow.
    mutating func adds(_ kind: Job.Kind) {
        isDrawnLast = true
        waiting += [Job(place: letters, kind: kind)]
    }

    /// No more words come, so what was drawn after the last ones belongs to these. Returns where that is now.
    mutating func ends() -> Int? {
        isOver = true
        guard isDrawnLast, letters > stretch, waiting.last?.place == letters else { return nil }
        let last = letters, first = stretch
        waiting = waiting.map { $0.place == last ? Job(place: first, kind: $0.kind) : $0 }
        return first
    }

    /// It comes at once, with what was begun last, before everything else.
    mutating func addsNow(_ kind: Job.Kind) { waiting = [Job(place: sentence, kind: kind)] + waiting }

    /// So many letters are said in between that are not Claude's. What comes after them comes as much later.
    /// - Parameter place: How much of the answer the voice was given until then.
    mutating func hears(aside count: Int, after place: Int) {
        func moved(_ old: Int) -> Int { old < place ? old : old + count }
        (letters, stretch) = (moved(letters), moved(stretch))
        waiting = waiting.map { Job(place: moved($0.place), kind: $0.kind) }
        stretches = Dictionary(uniqueKeysWithValues: stretches.map { (moved($0.key), $0.value) })
        asides += [(place, count)]
    }

    /// How much of Claude's own words that is, without what was said in between. The steps of a board count only these.
    func claudes(_ heard: Int) -> Int { heard - asides.reduce(0) { $0 + max(0, min($1.count, heard - $1.place)) } }

    /// Nothing waits any more.
    mutating func clears() { (waiting, latest) = ([], nil) }

    /// Whether something that can be seen comes with the words that are being said, or is late already.
    /// - Parameter voice: As in `next(voice:at:)`.
    func hasDue(voice: Int?) -> Bool { waiting.contains { $0.kind != .wipe && $0.place <= voice ?? .max } }

    /// The same, as long as nothing of these words was drawn.
    func hasFirstDue(voice: Int?) -> Bool { hasDue(voice: voice) && (freeAt == .distantPast || !waiting.contains { $0.place == sentence }) }

    /// What to do now.
    /// - Parameter voice: How much was said so far, with all but the end of the sentence that is being said. Nil once the voice is done:
    ///   then nothing can be late.
    func next(voice: Int?, at now: Date) -> Step {
        let due = voice.map { voice in waiting.prefix { $0.place <= voice } } ?? waiting[...]
        guard let job = due.first, let newest = due.last else { return .none }
        let isLate = voice != nil && newest.place > sentence && freeAt != .distantPast
        if now < freeAt { return isLate && !isHurried ? .hurry : .wait }
        let reading = !hasLabel ? 0 : voice == nil && waiting.count > 2 ? Pace.quickReading : Pace.reading
        if !isLate, now < freeAt.addingTimeInterval(reading) { return .wait }
        // Lines without a label that belong to the same words are one drawing.
        let goesOn = !hasLabel && job.place == sentence && freeAt != .distantPast
        return .begin(job, voice != nil && newest.place > job.place ? .most : isHurried || goesOn ? .some : freeAt == .distantPast ? .first : .none)
    }

    mutating func begins(_ job: Job, until end: Date, hasLabel: Bool = true) {
        waiting = waiting.filter { $0 != job }
        (sentence, freeAt, isHurried, self.hasLabel, latest) = (job.place, end, false, hasLabel, job)
    }

    /// Nobody has seen yet what was begun last, so it waits once more. Nil if there is nothing.
    mutating func takesBack() -> Job? {
        guard let job = latest else { return nil }
        (waiting, latest, freeAt) = ([job] + waiting, nil, .distantPast)
        return job
    }

    /// The marks of one layer that still wait are on another one now, at the same places in its list.
    mutating func moves(from old: UUID, to new: UUID) {
        func moved(_ job: Job) -> Job { if case .mark(old, let index) = job.kind { Job(place: job.place, kind: .mark(new, index)) } else { job } }
        (waiting, latest) = (waiting.map(moved), latest.map(moved))
    }

    /// It is about another place now.
    mutating func aims(_ old: Job.Kind, at new: Job.Kind) { waiting = waiting.map { $0.kind == old ? Job(place: $0.place, kind: new) : $0 } }

    /// It is not drawn at all.
    mutating func skips(_ job: Job) { drops { $0 == job } }
    mutating func drops(_ isGone: (Job) -> Bool) { waiting = waiting.filter { !isGone($0) } }

    /// Returns by when it has to be done.
    mutating func hurries(at now: Date) -> Date {
        (freeAt, isHurried) = (min(freeAt, now.addingTimeInterval(Pace.hurry)), true)
        return freeAt
    }
}
