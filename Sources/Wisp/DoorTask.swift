import Foundation
import WispDoor
import WispHandsCore

/// What somebody at the door gets back.
struct DoorReport: Error, Equatable {
    var parts: [DoorPart]
    /// Whether it did not happen, or not all of it.
    var hasFailed = false

    init(parts: [DoorPart], hasFailed: Bool = false) { (self.parts, self.hasFailed) = (parts, hasFailed) }
    init(_ words: String, hasFailed: Bool = false) { self.init(parts: [.text(words)], hasFailed: hasFailed) }
}

/// One thing that Wisp does for somebody at the door. Several calls can wait for its end.
@MainActor
final class DoorTask {
    /// In plain words. Nil for steps.
    let words: String?
    let sender: DoorSender
    let host: DoorHost
    /// Where it is noted what was carried out.
    let log: TaskLog
    private let before: TaskTrace
    /// What Wisp has told the person before, or meanwhile about something of their own.
    var noticeBefore: String?
    /// Nil until there is any, and for good if it ends before.
    var work: Task<Void, Never>?
    /// Everything that Wisp would have said aloud.
    var said: [String] = []
    /// It did not come to an end, and what was said tells why.
    var hasTrouble = false
    /// A short command has changed something on the Mac. Nobody keeps a log of those.
    var hasWorked = false
    /// Whoever wanted it has stopped it, and not the person.
    var isUnwanted = false
    private(set) var report: DoorReport?
    /// How it looks after the steps, for those who wait for that. Wisp keeps no picture for later.
    private(set) var look: [DoorPart] = []
    /// Where the steps have led to, if nobody was there to get that look. It is taken once somebody asks.
    private(set) var isLookDue = false
    var place: WispHandsCore.FrontApp?

    private var began: Int?
    /// The calls that wait for its end.
    private var calls: Set<Int> = []
    private var waiting: [UUID: CheckedContinuation<Void, Never>] = [:]

    var isOver: Bool { report != nil }
    var isAwaited: Bool { !calls.isEmpty }

    init(_ words: String?, for visitor: DoorVisitor, after notice: String?) {
        (self.words, sender, host, noticeBefore) = (words, visitor.sender, visitor.host, notice)
        (log, before) = (visitor.log, visitor.log.trace)
    }

    /// What was carried out of it. Nil as long as only the task before is known.
    var trace: TaskTrace? { log.trace == before ? nil : log.trace }

    /// The first end counts.
    /// - Parameter look: Nil if there should be one and nobody has taken it.
    func finish(_ report: DoorReport, look: [DoorPart]? = []) {
        guard !isOver else { return }
        self.report = report
        if let look, isAwaited { self.look = look } else { isLookDue = look?.isEmpty != true }
        let all = waiting.values
        waiting = [:]
        all.forEach { $0.resume() }
    }

    func dropLook() { look = [] }
    func takesLook() { isLookDue = false }

    // MARK: - Whoever waits

    /// The first call is the one that has begun it.
    func join(_ call: Int) {
        began = began ?? call
        calls.insert(call)
    }

    func answered(_ call: Int) {
        calls.remove(call)
        if calls.isEmpty { dropLook() }
    }

    /// - Returns: Whether nobody wants it any more: this was the call that has begun it, or the last one that waited for it.
    func letGo(of call: Int) -> Bool { calls.remove(call) != nil && (call == began || calls.isEmpty) }

    /// Returns at its end, or after that time.
    func wait(atMost limit: Duration?) async {
        guard !isOver else { return }
        let me = UUID()
        let patience = limit.map { limit in
            Task { [weak self] in
                do { try await Task.sleep(for: limit) } catch { return }  // it is over
                self?.waiting.removeValue(forKey: me)?.resume()
            }
        }
        await withCheckedContinuation { waiting[me] = $0 }
        patience?.cancel()
    }
}
