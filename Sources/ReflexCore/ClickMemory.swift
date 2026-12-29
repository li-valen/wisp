import Foundation
import LiveWatchCore

/// What was clicked and has not changed since. Such a thing is left out when the next one is looked for, or a target would be hit twice before the page has
/// taken it away. Hears of every picture on the thread of the capture.
final class ClickMemory: @unchecked Sendable {  // everything mutable is guarded by `lock`
    private struct Entry {
        let at: Double
        let box: PixelRect
        /// Of something large only the middle.
        let look: ColorPicture.Patch
        var hasChanged = false
    }

    /// What was clicked may move on, or be drawn once more in the same place. For so long it counts as the same thing if it is no further away than it can have
    /// come: so many pixels at once, and so many a second. One that has jumped is a new one.
    static let echo = 0.06
    private static let reach = (atOnce: 8.0, inASecond: 400.0)
    /// Whatever stands there after that is meant to be clicked again.
    static let longest = 0.5
    private static let most = 60, largest = 160

    private let lock = NSLock()
    private var entries: [Entry] = []
    /// The last one, with the picture of then.
    private var last: (box: PixelRect, picture: ColorPicture)?

    func clicked(_ box: PixelRect, in picture: ColorPicture, at moment: Double) {
        let side = Self.largest, middle = PixelRect.around(box.midX, box.midY, side).intersection(box) ?? box
        let entry = Entry(at: moment, box: box, look: picture.patch(middle))
        lock.withLock {
            entries = entries.suffix(Self.most - 1) + [entry]
            last = (box, picture)
        }
    }

    func saw(_ picture: ColorPicture) {
        lock.withLock {
            guard entries.contains(where: { !$0.hasChanged }) else { return }
            entries = entries.map { entry in
                guard !entry.hasChanged, !picture.shows(entry.look) else { return entry }
                var next = entry
                next.hasChanged = true
                return next
            }
        }
    }

    /// Whether this is still what was clicked. For a text any change elsewhere since then is enough: "SEEN" stands there again and again.
    func isStale(_ box: PixelRect, in picture: ColorPicture, at now: Double, isText: Bool = false) -> Bool {
        let (entries, last) = lock.withLock { (entries, last) }
        if isText, let last, last.box.containsMiddle(of: box), picture.serial > last.picture.serial, Self.hasChangedElsewhere(picture, last) { return false }
        return entries.contains { entry in
            let age = now - entry.at, isHere = entry.box.containsMiddle(of: box)
            if !isText, age < Self.echo, Self.distance(entry.box, box) <= Self.reach.atOnce + Self.reach.inASecond * age { return true }
            return !entry.hasChanged && age < Self.longest && isHere
        }
    }

    private static func distance(_ one: PixelRect, _ other: PixelRect) -> Double {
        let (across, down) = (Double(one.midX - other.midX), Double(one.midY - other.midY))
        return (across * across + down * down).squareRoot()
    }

    private static func hasChangedElsewhere(_ picture: ColorPicture, _ last: (box: PixelRect, picture: ColorPicture)) -> Bool {
        // What was clicked by its words is larger than they are, and many a button gets a ring around it once it is pressed.
        let button = last.box.padded(by: max(8, last.box.height * 3 / 2))
        return LookFinder.changes(picture, last.picture, in: picture.frame).contains { $0.count >= 3 && !button.containsMiddle(of: $0.box) }
    }

    /// Where something was clicked within that time.
    func boxes(since moment: Double) -> [PixelRect] { lock.withLock { entries.filter { $0.at >= moment }.map(\.box) } }
    func wasLast(_ box: PixelRect) -> Bool { lock.withLock { last?.box.containsMiddle(of: box) ?? false } }
}

/// How close the clicks of a burst come. The page says by itself when that was too close: the same board comes again.
struct ReflexPace: Equatable {
    private static let close = 0.003
    /// A page that answers later than this was busy with something else.
    private static let slow = 0.1
    /// So many boards have to go well one click at a time before the quick way is tried again.
    private static let enough = 3

    /// Nil waits after each click until it can be seen. A page may take only one click with each picture that it draws, and that is never too soon for it.
    private(set) var seconds: Double? = Self.close
    private var lastCount = 0, good = 0
    /// Whether it was only slow for a while, as one that was hidden or is still being loaded. The second time it is just like that.
    private var mayReturn = true

    /// - Parameter answer: How long after its last click the board before could be seen to change.
    mutating func board(of count: Int, answer: Double) {
        defer { lastCount = count }
        if count > 1, count == lastCount {
            (mayReturn, good) = (mayReturn && seconds != nil && answer > Self.slow, 0)
            seconds = nil
        } else if seconds == nil, mayReturn {
            good += 1
            if good >= Self.enough { (seconds, mayReturn) = (Self.close, false) }
        }
    }
}

/// How long after a round of lights a page takes clicks. It drops those that come before, and says nothing about it, so this closes in on the moment round by
/// round.
struct ReadyTime: Equatable {
    private static let enough = 0.035, frame = 0.017, quick = 0.045, few = 3

    /// The latest click that was dropped, and the earliest one that was not, both since the last light went out.
    private var dropped = 0.0, worked: Double?
    /// The longest time that a click has needed until it could be seen, and how many there were.
    private var slowest = 0.0, answers = 0

    /// How long to wait for the answer to a click before it goes out again. Another one where the first has worked ends the game, so a busy Mac gets much more time.
    var answer: Double { answers < Self.few ? 0.3 : slowest < Self.quick ? 0.1 : min(slowest * 5, 0.6) }

    var next: Double {
        guard let worked else { return dropped }
        return worked - dropped > Self.enough ? (worked + dropped) / 2 : worked
    }

    mutating func wasDropped(at time: Double) {
        dropped = max(dropped, time)
        // What has worked once at nearly the same time was luck.
        if let worked, worked - dropped < Self.frame { self.worked = nil }
    }

    /// - Parameter answer: How long it took until it could be seen.
    mutating func hasWorked(at time: Double, after answer: Double) { (worked, slowest, answers) = (min(worked ?? time, time), max(slowest, answer), answers + 1) }
}
