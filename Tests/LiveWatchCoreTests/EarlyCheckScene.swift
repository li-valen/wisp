import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// A mail window with a Send button, and everything an `EarlyCheck` needs around it.
struct EarlyCheckScene {
    static let send = HandCommand.click(.element(ElementID(2)))
    static let archive = HandCommand.click(.element(ElementID(1)))

    let clock = VirtualClock()
    let log = CallLog()
    let risks = Risks()
    let feed: FakeFeed
    let listing: Listing
    let check: EarlyCheck

    init(
        takes duration: Duration = .zero, failing failures: Int = 0, isDeaf: Bool = false, changes: [ScreenChange] = [],
        displays: [LiveDisplay] = [.madeUp()], asks: Bool = true
    ) {
        feed = FakeFeed(displays: displays)
        listing = Listing(log: log, clock: clock, duration: duration, failures: failures, isDeaf: isDeaf)
        check = EarlyCheck(
            listing: listing, frames: feed, changes: FakeChanges(changes), clock: clock,
            risk: { asks ? RiskJudge.risk(of: $0, in: $1, typed: "") : nil }, onRisk: { [risks] in risks.add($0) }
        )
    }

    static var list: ElementList {
        ElementList(app: Listing.mail, elements: [
            ScreenElement(id: ElementID(1), kind: .button, name: "Archive", frame: CGRect(x: 30, y: 30, width: 60, height: 20)),
            ScreenElement(id: ElementID(2), kind: .button, name: "Send", frame: CGRect(x: 120, y: 30, width: 60, height: 20)),
        ])
    }

    static func turn(_ request: String = "Send the email", number: Int = 1) -> HandsTurn {
        HandsTurn(
            number: number, request: request, look: ScreenLook(pictures: [], screens: screens, list: list)
        )
    }

    static let screens = [LiveDisplay.madeUp().numbered(1)]

    /// How often the real listing was asked to aim.
    var looks: Int { listing.asked.count }

    /// Until the early look has begun, and with it asked the listing.
    func waitForLooks(_ count: Int) async throws {
        try await Self.waitUntil { looks >= count }
    }

    func aim(_ command: HandCommand = send, on screens: [ScreenFrame] = screens) async throws -> Aim {
        try await check.aim(command, on: screens)
    }
}

// Nested, because every part's tests end up in the same module.
extension EarlyCheckScene {
    struct NeverCame: Error {}

    /// Waits in real time, but only briefly.
    static func waitUntil(_ isTrue: () -> Bool) async throws {
        let giveUp = ContinuousClock.now + .seconds(5)
        while !isTrue() {
            guard ContinuousClock.now < giveUp else { throw NeverCame() }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    final class Risks: @unchecked Sendable {
        private let lock = NSLock()
        private var risks: [Risk] = []

        var all: [Risk] { lock.withLock { risks } }

        func add(_ risk: Risk) {
            lock.withLock { risks.append(risk) }
        }
    }

    /// Like HANDS.md's reader, which takes its time in a slow app. The first `failures` looks end in an error. Each look has a
    /// number in its label, so that a test can tell a new one from an old one.
    final class Listing: ElementListing, @unchecked Sendable {
        static let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "New Message")

        private let log: CallLog
        private let clock: any WatchClock
        private let duration: Duration
        private let failures: Int
        /// Goes on when cancelled, as the real reader does while it waits for an app.
        private let isDeaf: Bool
        private let lock = NSLock()
        private var commands: [HandCommand] = []
        private var cancelled = 0

        init(log: CallLog, clock: any WatchClock, duration: Duration, failures: Int, isDeaf: Bool) {
            self.log = log
            self.clock = clock
            self.duration = duration
            self.failures = failures
            self.isDeaf = isDeaf
        }

        var asked: [HandCommand] { lock.withLock { commands } }
        var cancelledLooks: Int { lock.withLock { cancelled } }

        func begin() async { log.add("begin listing") }

        func read() async throws -> ElementList {
            log.add("read")
            return EarlyCheckScene.list
        }

        func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
            let number = lock.withLock {
                commands.append(command)
                return commands.count
            }
            do {
                let end = clock.now + duration
                let answer = Task { [clock] in try await clock.sleep(until: end) }
                try await withTaskCancellationHandler { try await answer.value } onCancel: { if !isDeaf { answer.cancel() } }
            } catch {
                lock.withLock { cancelled += 1 }
                throw error
            }
            guard number > failures else { throw HandsFailure.gone }
            guard case let .click(.element(id), _) = command,
                  let element = EarlyCheckScene.list.elements.first(where: { $0.id == id }) else { return Aim(label: "\(number)") }
            return Aim(
                point: CGPoint(x: element.frame.midX, y: element.frame.midY), label: "\(number)",
                context: ActionContext(app: Self.mail, kind: element.kind, name: element.name)
            )
        }
    }
}
