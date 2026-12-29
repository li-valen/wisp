import CoreGraphics
import Foundation
import WispCanvas
import WispCore

/// What drawing has to know about an answer that also does things on the Mac. It can have several replies, because Claude looks at the
/// screen again in between. All of them draw on the same boards.
extension Drawings {
    /// One reply is complete, and another may follow. Returns the words that were held back at its end.
    func endReply() -> String {
        let rest = spoken(answer.splitter.lastLines())
        wordsEnded()
        replyEnds()
        return rest
    }

    /// The next reply is about these pictures, so its marks count in their pixels. One that was not taken anew is empty.
    /// - Parameter isSamePage: The window in front shows what it did in the last ones. What is marked there stays, and what waits for its words still comes.
    func lookAnew(at pictures: [CapturedScreen], isSamePage: Bool = false) {
        lookAway()
        if isSamePage, screens.hasMarks || !answer.queue.isEmpty, screens.map(\.picture) == pictures.map(\.image.size) {
            (answer.pictures, answer.isBlind) = (pictures, false)
            keeper.goesOn(with: pictures)
            return readPictures(isAnew: true)
        }
        forgetTheRest()
        removeMarks()
        screens = Self.screens(for: pictures)
        (answer.pictures, answer.isBlind) = (pictures, false)
        keeper.begins(with: pictures)
        readPictures()
    }

    /// They have said something to the task, so nothing more of this reply comes, and the voice was stopped. What can be seen stays until the next look.
    func dropsReply() {
        isPaused = false
        forgetTheRest()
        forgetsComing()
        boardsAreTold()
        answer.splitter = AnswerSplitter()
        // Everything until now counts as heard, and the voice counts from the beginning again.
        answer.voiceStart = (given?() ?? 0) - answer.queue.letters
    }

    /// Which window a step changes.
    enum ChangedWindow: Equatable {
        case front
        case numbered(UInt32)
        /// It only brings another one up, or it happens where nothing is marked.
        case none
    }

    /// A step is about to change what is on the screens. What was marked before would sit on the wrong thing, so it goes, and nothing is
    /// marked or pointed at until there are new pictures. Boards stay, and so do marks that are kept, unless their own window changes.
    /// - Parameter isCovered: Whether it happens behind what the person has in front, see `changesBehind(_:)`.
    func screenChanges(_ window: ChangedWindow = .front, isCovered: Bool = false) {
        if isCovered, areTheirMarksUp || keeper.knowsWindows { return changesBehind(window) }
        lookAway()
        forgetTheRest()
        removeMarks()
        answer.isPointing = false
        keeper.screenChanged()
        switch window {
        case .front: keeper.stepped(in: nil)
        case let .numbered(number): keeper.stepped(in: number)
        case .none: break
        }
        // What they can read there is as good as known until somebody has looked again, and boards keep off it.
        screens = screens.map { $0.cleared() }
        (answer.isBlind, answer.pictures, onPoint, onMark, onDraw, onSetOut) = (true, [], nil, nil, nil, nil)
    }

    /// What they have in front is as it was in the pictures. So what is marked there stays, and what waits for its words still comes. Only what stands in the
    /// window that changes goes, and nothing new is marked: the next pictures show that window alone.
    private func changesBehind(_ window: ChangedWindow) {
        lookAway()
        answer.isBlind = true
        guard case let .numbered(number) = window else { return }
        keeper.stepped(in: number)
        erases({ keeper.marks(on: $0, in: number) }, andPlaces: { keeper.stands($0, in: number) })
    }

    /// Takes away these marks, and what still waits for its words at such places.
    func erases(_ marks: (DrawnScreen) -> Set<Int>, andPlaces isGone: (CGPoint) -> Bool) {
        changesMarks { $0.map { $0.erasing(marks($0)) } }
        keeper.changed(to: screens)
        answer.queue.drops { job in
            switch job.kind {
            case let .mark(layer, index): !screens.contains { $0.layer == layer && $0.left.contains(index) }
            case let .point(target): spot(of: target).map { isGone($0.0) } ?? false
            case .wipe: false
            }
        }
        comesBack()
    }

    /// A button is pressed there, or a text goes in, on the page that they have in front. Only what is marked on that very thing goes. As soon as the window is
    /// scrolled, or shows something else, the rest does.
    /// - Parameter touched: On the desktop. Null if nobody knows where.
    /// - Returns: False if nobody knows the windows, and then all of it has to go.
    func touches(_ touched: CGRect, in window: UInt32) -> Bool {
        guard keeper.knowsWindows else { return false }
        keeper.follows(window)
        func isGone(_ spot: CGPoint) -> Bool { touched.contains(spot) }
        erases({ screen in Set(zip(screen.marks.indices, screen.middles).filter { isGone($1) }.map(\.0)) }, andPlaces: isGone)
        return true
    }

    /// Whether the companion draws something, or is on its way to do that. A step does not call it away, and does not wait for it.
    var isPenBusy: Bool {
        let now = now()
        return screens.contains { screen in screen.left.contains { screen.cues.indices.contains($0) && now < screen.cues[$0].pen?.end ?? .distantPast } }
            || answer.isPointing && now < answer.arrival || answer.ahead != nil
    }
}
