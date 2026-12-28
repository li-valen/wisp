import Combine
import Foundation
import WispCore
import WispVisuals

/// The sentence that is being said, on the slip beside the ember, while there is nothing else of the answer to see. `Speaker` owns it and tells
/// it how far the voice is, and `WrittenVoice` is the one place where words stand, whether they are heard or read.
///
/// Nothing is measured or laid out before the voice is heard, so no sentence comes later because of this.
@MainActor
final class Captions {
    /// What is known about the next line of an answer that is still arriving.
    enum NextLine {
        /// All of it is here.
        case end
        case words, unknown, drawing
        /// A board that opens as soon as all of it is here, which mostly takes a second or two.
        case board
    }

    private enum Pace {
        static let look: Duration = .milliseconds(50)
        /// How often it looks before it comes up all the same. With the plan, an answer comes in pieces up to 0.5 s apart, and a caption that is
        /// gone again after a moment only flickers.
        static let looks: [NextLine: Int] = [.end: 0, .words: 5, .unknown: 7, .drawing: 12, .board: 20]
        /// So long it can be read before something takes its place that could wait, in seconds.
        static let least: TimeInterval = 0.9
        /// What goes away often only makes room, such as marks before a step and a board before another one.
        static let back: Duration = .milliseconds(600)
    }

    private struct Sentence {
        /// Fewer letters are a word such as "Yes.", which is over before anybody has looked.
        private static let shortest = 12
        private static let pauses = ",;:、，；："

        let text: String
        let letters: Int
        /// What stood there once never grows.
        var hasComeUp = false

        init(_ text: String) { (self.text, letters) = (text, text.letterCount) }

        /// The voice gets the beginning of an answer up to its first comma, so that it starts early.
        var isPart: Bool { !hasComeUp && (letters < Self.shortest || text.last.map(Self.pauses.contains) == true) }
    }

    private typealias Line = (letters: Range<Int>, slip: SlipText)

    /// The switch "Captions".
    var isWanted: () -> Bool = { false }
    /// Whether something of the answer is on a screen.
    var isShowing: () -> Bool = { false }
    var nextLine: () -> NextLine = { .end }
    var now: () -> Date = { .now }
    /// Whether the open panel has these words already.
    var isInPanel: (String) -> Bool = { _ in false }
    /// Words that hang in the bubble, so no sentence of them gets a slip. Until `forget()`.
    var inBubble: String?
    /// Ends the watch on what the answer shows, and on the switch, see `AppState.connectCaptions`.
    var watching: Set<AnyCancellable> = []

    private let paper: WrittenVoice
    private var sentences: [Sentence] = []
    /// How many letters of all that were said. Letters and digits are the same in every form of a sentence, but blanks and commas are not.
    private var place = 0
    private var isTalking = false
    private var breath = BreathGroups.longest
    /// The letters of the slip that stands there, or of the one that the panel makes needless, with its sentence.
    private var shown: (letters: Range<Int>, inPanel: String?)?
    private var hasGivenWay = false
    private var looks = 0
    /// Since when words stand there without a break.
    private var since = Date.distantPast
    private var isPaused = false
    private var waiting: Task<Void, Never>?

    init(on paper: WrittenVoice) { self.paper = paper }

    // MARK: - The voice

    /// The voice was given this, after everything that it has already.
    func add(_ sentence: String) { sentences += [Sentence(sentence)] }

    /// The voice has come to another word.
    /// - Parameters:
    ///   - place: How many letters it has said until then, see `Speaker.place`.
    ///   - breath: How much it says at once.
    func hears(at place: Int, breath: Int) {
        (self.place, isTalking, self.breath) = (place, true, breath)
        look()
    }

    /// The voice has nothing more to say, at least for now. The last words stay a moment longer.
    func voiceEnded() {
        stopWaiting()
        (place, isTalking, shown) = (letters, false, nil)
        paper.captionWasHeard()
    }

    func pause() {
        isPaused = true
        stopWaiting()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        look()
    }

    /// The answer is over, or it is written from here on.
    func forget() {
        stopWaiting()
        (sentences, place, isTalking, shown, inBubble) = ([], 0, false, nil, nil)
        (hasGivenWay, isPaused) = (false, false)
    }

    // MARK: - What else there is to see

    /// Something of the answer is about to come onto a screen. Call it before that is there, or the slip would first step aside.
    func giveWay() {
        stopWaiting()
        (shown, hasGivenWay) = (nil, true)
        paper.takeDownCaption()
    }

    /// The voice has moved on, something was drawn or has gone, or a setting has changed.
    func look() {
        guard isTalking, !isPaused else { return }
        guard let shown else { return comeUp() }
        if !isWanted() || isShowing() { return giveWay() }
        let hasLeftPanel = shown.inPanel.map { !isInPanel($0) } ?? false
        if hasLeftPanel || !shown.letters.contains(place) { putUp() }
    }

    /// Whether these words stand there, or will once the voice gets to them.
    func has(_ words: String) -> Bool {
        guard isWanted(), !isShowing() else { return false }
        var end = 0
        let unheard = sentences.filter { sentence in
            end += sentence.letters
            return end > place && !hangsInBubble(sentence.text)
        }
        return ([standing].compactMap { $0 } + unheard.map(\.text)).joined(separator: " ").hasWords(of: words)
    }

    /// What is left to write when the voice falls silent, from the slip that stands there on. Nil if none does.
    var rest: [String]? {
        guard standing != nil, let first = shown?.letters.lowerBound else { return nil }
        var start = 0
        return sentences.flatMap { sentence in
            defer { start += sentence.letters }
            if start > first { return [sentence.text] }
            return lines(of: sentence, from: start).filter { $0.letters.lowerBound >= first }.map { $0.slip.words }
        }
    }

    private func hangsInBubble(_ words: String) -> Bool { inBubble?.hasWords(of: words) == true }
    private var letters: Int { sentences.reduce(0) { $0 + $1.letters } }
    private var standing: String? { paper.slip.flatMap { $0.isCaption ? $0.text.words : nil } }

    /// Whether nobody can have read them yet.
    var hasJustComeUp: Bool { standing != nil && now().timeIntervalSince(since) < Pace.least }

    // MARK: - Coming and going

    /// Nothing stands there yet, or it gave way. The last words of a moment ago only make room for the next ones, so these need not wait.
    private func comeUp() {
        guard waiting == nil, isTalking, isWanted() else { return }
        guard !isShowing() else { return hasGivenWay = true }
        if hasGivenWay { return after(Pace.back) { $0.hasGivenWay = false } }
        if paper.slip?.isCaption != true, looks < Pace.looks[nextLine()] ?? 0 { return after(Pace.look) { $0.looks += 1 } }
        putUp()
    }

    /// At once, in the place of the slip before.
    private func putUp() {
        guard let (sentence, start) = join(), let line = lines(of: sentence, from: start).first(where: { place < $0.letters.upperBound }) else { return }
        let (isInBubble, inPanel) = (hangsInBubble(sentence.text), isInPanel(sentence.text) ? sentence.text : nil)
        (shown, looks) = ((line.letters, isInBubble ? nil : inPanel), 0)
        if isInBubble || inPanel != nil { return paper.takeDownCaption() }
        if standing == nil { since = now() }
        paper.putUp(caption: line.slip)
    }

    /// The sentence that the voice is at, and how many letters come before it. Nil after the last one. A part of a sentence, or a word, stands
    /// together with what follows if that is here by now and all of it fits on one slip.
    private func join() -> (sentence: Sentence, start: Int)? {
        var (start, before, rest) = (0, [Sentence](), sentences[...])
        while var sentence = rest.popFirst() {
            while sentence.isPart, let next = rest.first {
                let both = Sentence(sentence.text + " " + next.text)
                guard SlipText.captions(of: both.text, breath: breath).count == 1 else { break }
                (sentence, rest) = (both, rest.dropFirst())
            }
            sentence.hasComeUp = true
            before += [sentence]
            if place < start + sentence.letters {
                sentences = before + rest
                return (sentence, start)
            }
            start += sentence.letters
        }
        return nil
    }

    private func lines(of sentence: Sentence, from start: Int) -> [Line] {
        var end = start
        return SlipText.captions(of: sentence.text, breath: breath).map { slip in
            let first = end
            end += slip.words.letterCount
            return (first ..< end, slip)
        }
    }

    // MARK: - Waiting

    private func after(_ time: Duration, _ act: @escaping @MainActor (Captions) -> Void) {
        waiting = Task { [weak self, clock = paper.clock] in
            // Sleeping only fails when it was cancelled, and it can end normally although the cancellation came first.
            do { try await clock.sleep(for: time) } catch { return }
            guard !Task.isCancelled, let self else { return }
            waiting = nil
            act(self)
            comeUp()
        }
    }

    private func stopWaiting() {
        waiting?.cancel()
        (waiting, looks) = (nil, 0)
    }
}

extension String {
    /// Letters and digits, as the steps of a board count them. These stay the same however a sentence is cut, and blanks and commas do not.
    var letterCount: Int { VoicePlace.start.after(self).letters }

    /// Whether these words are in here, one after the other, whatever blanks are between them.
    func hasWords(of other: String) -> Bool {
        let (all, wanted) = (split(whereSeparator: \.isWhitespace), other.split(whereSeparator: \.isWhitespace))
        guard !wanted.isEmpty, wanted.count <= all.count else { return false }
        return (0 ... all.count - wanted.count).contains { all[$0 ..< $0 + wanted.count].elementsEqual(wanted) }
    }
}
