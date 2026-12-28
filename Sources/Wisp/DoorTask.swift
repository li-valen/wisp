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
    let words: String
    let sender: DoorSender
    let host: DoorHost
    /// Where it is noted what was carried out.
    let log: TaskLog
    private let before: TaskTrace
    /// Nil until there is any, and for good if it ends before.
    var work: Task<Void, Never>?
    /// Everything that Wisp would have said aloud.
    var said: [String] = []
    /// Whoever wanted it has stopped it, and not the person.
    var isUnwanted = false
    private(set) var report: DoorReport?

    private var began: Int?
    /// The calls that wait for its end.
    private var calls: Set<Int> = []
    private var waiting: [UUID: CheckedContinuation<Void, Never>] = [:]

    var isOver: Bool { report != nil }

    init(_ words: String, for visitor: DoorVisitor, log: TaskLog) {
        (self.words, self.sender, self.host) = (words, visitor.sender, visitor.host)
        (self.log, before) = (log, log.trace)
    }

    /// What was carried out of it. Nil as long as only the task before is known.
    var trace: TaskTrace? { log.trace == before ? nil : log.trace }

    /// The first end counts.
    func finish(_ report: DoorReport) {
        guard !isOver else { return }
        self.report = report
        let all = waiting.values
        waiting = [:]
        all.forEach { $0.resume() }
    }

    // MARK: - Whoever waits

    /// The first call is the one that has begun it.
    func isAwaited(by call: Int) {
        began = began ?? call
        calls.insert(call)
    }

    func hasAnswered(_ call: Int) {
        calls.remove(call)
    }

    /// Whether nobody wants it any more now that this call was let go: the one that has begun it, or the last one that waited for it.
    func isLetGo(by call: Int) -> Bool { calls.remove(call) != nil && (call == began || calls.isEmpty) }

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
