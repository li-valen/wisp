import Foundation

/// What the person says to Wisp while a task goes on, and wants to have in that task: "no, the other one", "also add Sam", "what does that mean?".
public struct TheirWords: Sendable {
    public let text: String
    /// What belongs to it, such as what they have circled. Wisp's own words.
    public var note: String?
    /// Their own screen as they said it, if it is about that and the task works somewhere else.
    public var pictures: [HandsPicture] = []

    public init(_ text: String, note: String? = nil, pictures: [HandsPicture] = []) { (self.text, self.note, self.pictures) = (text, note, pictures) }
}

/// They have said something to the task, so nothing more of the reply counts. Nothing of the step was done yet.
struct TheySpoke: Error {}

/// Keeps their words from the moment when they are known until Claude gets them, and breaks off what is still being done for the reply before.
@MainActor
final class TaskWords {
    private let rest: HandsRest
    private var waiting: [TheirWords] = []
    private var isOver = false
    /// Ends the reply that is being played. Nil between two of them.
    private var endsReply: (() -> Void)?
    /// Ends what only waits. Nothing is lost with that.
    private var endsWait: (() -> Void)?

    init(rest: HandsRest) { self.rest = rest }

    var areNew: Bool { !waiting.isEmpty }

    /// False once the task takes nothing more. Then it is a question of its own.
    /// - Parameter canWait: A program plays, and this is not about it. Claude gets it with the next turn, and nothing is broken off for it.
    func hear(_ words: TheirWords, canWait: Bool = false) -> Bool {
        guard !isOver else { return false }
        waiting += [words]
        if canWait { return true }
        if endsReply != nil { rest.breaksOff = true }
        endsReply?()
        endsWait?()
        return true
    }

    /// Claude gets them now.
    func take() -> [TheirWords] {
        defer { waiting = [] }
        return waiting
    }

    /// The task is over.
    func close() { isOver = true }

    /// Plays a reply, which ends as soon as they say something.
    func during<Value>(_ play: () async throws -> Value, orElse end: @escaping () -> Void) async rethrows -> Value {
        endsReply = end
        defer { (endsReply, rest.breaksOff) = (nil, false) }
        return try await play()
    }

    /// Does something that only waits, and throws `TheySpoke` as soon as they say something.
    func cutting<Value: Sendable>(_ wait: @escaping @MainActor () async throws -> Value) async throws -> Value {
        guard endsReply != nil else { return try await wait() }
        guard !areNew else { throw TheySpoke() }
        let work = Task { try await wait() }
        endsWait = { work.cancel() }
        defer { endsWait = nil }
        do {
            let value = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            guard !areNew else { throw TheySpoke() }
            return value
        } catch {
            try Task.checkCancellation()
            throw areNew ? TheySpoke() : error
        }
    }

    /// The same for a wait between two replies. It ends as soon as they say something, and that is all.
    func shortening(_ wait: @escaping @MainActor () async throws -> Void) async throws {
        guard !areNew else { return }
        let work = Task { try await wait() }
        endsWait = { work.cancel() }
        defer { endsWait = nil }
        do { try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() } } catch {
            try Task.checkCancellation()
            if !areNew { throw error }
        }
    }
}
