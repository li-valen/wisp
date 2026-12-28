import Foundation
import WispHandsCore

/// Asks a browser by Apple event and waits for its answer, never on the main thread and never for good.
///
/// macOS asks the person once for each browser whether Wisp may. That happens here, the first time somebody asks about the code of a page, and
/// not before. Never while a task goes on: the question would come up in the middle of
/// what they are doing somewhere else.
struct BrowserLine: Sendable {
    /// Whether Wisp may ask this process. With `true` macOS shows its question, and this returns once it is answered.
    let permission: @Sendable (pid_t, Bool) -> OSStatus
    /// Blocks until the answer is here or the time is over.
    let send: @Sendable (NSAppleEventDescriptor, TimeInterval) throws -> NSAppleEventDescriptor

    /// The script stops by itself after 0.4 s. A page that shows a message answers only once that is gone.
    private static let patience: TimeInterval = 3
    /// How long the person has for macOS's question before the answer goes on without it.
    var consent: Duration = .seconds(25)

    static let live = BrowserLine(permission: status, send: sendEvent)

    func answer(_ script: String, from process: pid_t, _ kind: BrowserKind, mayAsk: Bool = true) async throws -> String {
        try await checkPermission(process, kind, mayAsk: mayAsk)
        let send = send
        let answer: Result<String, any Error>? = await waiting(for: .seconds(Self.patience + 1)) {
            Result { try BrowserEvent.answer(in: try send(BrowserEvent.run(script, in: kind, process), Self.patience), from: kind) }
        }
        try Task.checkCancellation()
        do { return try answer?.get() ?? { throw PageTrouble.tookTooLong }() } catch let error as PageTrouble { throw error } catch {
            throw BrowserEvent.trouble((error as NSError).code, kind)
        }
    }

    private func checkPermission(_ process: pid_t, _ kind: BrowserKind, mayAsk: Bool) async throws {
        let permission = permission
        var status = await waiting(for: .seconds(1)) { permission(process, false) }
        if let known = status, BrowserEvent.trouble(Int(known), kind) == .unanswered {
            guard mayAsk else { throw PageTrouble.notAsked }
            status = await waiting(for: consent) { permission(process, true) }
            try Task.checkCancellation()
            guard status != nil else { throw PageTrouble.unanswered }
        }
        guard let status else { throw PageTrouble.tookTooLong }
        guard status == noErr else { throw BrowserEvent.trouble(Int(status), kind) }
    }

    @Sendable private static func status(of process: pid_t, asks: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(processIdentifier: process)
        return withExtendedLifetime(target) {
            target.aeDesc.map { AEDeterminePermissionToAutomateTarget($0, typeWildCard, typeWildCard, asks) } ?? OSStatus(procNotFound)
        }
    }

    @Sendable private static func sendEvent(_ event: NSAppleEventDescriptor, within time: TimeInterval) throws -> NSAppleEventDescriptor {
        // Fails instead of letting macOS ask in the middle of something: that is done above.
        let neverAsks = NSAppleEventDescriptor.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
        return try event.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord, neverAsks], timeout: time)
    }
}

/// Does work that blocks on a thread of its own. Nil when it takes longer than the limit, or when whoever waits is cancelled. The thread then
/// ends by itself, and nobody hears of it.
private func waiting<Value: Sendable>(for limit: Duration, _ work: @escaping @Sendable () -> Value) async -> Value? {
    let first = FirstAnswer<Value>()
    return await withTaskCancellationHandler {
        await withCheckedContinuation { done in
            first.wait(done)
            DispatchQueue(label: "com.valen.wisp.browser", qos: .userInitiated).async { first.give(work()) }
            DispatchQueue.global().asyncAfter(deadline: .now() + limit / .seconds(1)) { first.give(nil) }
        }
    } onCancel: {
        first.give(nil)
    }
}

/// Hands on the first answer and forgets the others.
private final class FirstAnswer<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var done: CheckedContinuation<Value?, Never>?
    private var early: Value??

    func wait(_ done: CheckedContinuation<Value?, Never>) {
        let known: Value?? = lock.withLock {
            if early == nil { self.done = done }
            return early
        }
        if let known { done.resume(returning: known) }
    }

    func give(_ value: Value?) {
        let waiting = lock.withLock {
            defer { done = nil }
            if done == nil, early == nil { early = .some(value) }
            return done
        }
        waiting?.resume(returning: value)
    }
}
