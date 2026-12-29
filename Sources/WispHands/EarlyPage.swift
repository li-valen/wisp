import Foundation
import os
import WispHandsCore

/// Opens a page while the person is still talking, because they have named it, and knows it again when a step wants it a moment later: opened twice it would be two tabs.
final class EarlyPage: AppOpening, Sendable {
    /// After that it counts as something of theirs.
    private static let life: Duration = .seconds(30)
    private static let look: Duration = .milliseconds(20)

    private struct Page {
        let id = UUID(), address: String, at: ContinuousClock.Instant
        var end: Result<HandsEffect, any Error>?
    }

    private struct NothingPosted: EventPosting { func post(_ event: InputEvent) {} }

    private let apps: any AppOpening
    /// How long ago the person pressed, clicked or scrolled something.
    private let sinceUse: @Sendable () -> Duration
    private let page = OSAllocatedUnfairLock<Page?>(initialState: nil)

    init(_ apps: any AppOpening, sinceUse: @escaping @Sendable () -> Duration) { (self.apps, self.sinceUse) = (apps, sinceUse) }

    /// Returns once it is there, as after a step. Cancelled before that, nothing is opened any more.
    func open(early url: URL) async throws {
        try Task.checkCancellation()
        let next = Page(address: Self.plain(url), at: .now), gate = InputGate(poster: NothingPosted())
        page.withLock { $0 = next }
        let result: Result<HandsEffect, any Error>
        do {
            let effect = try await withTaskCancellationHandler { try await apps.open(.link(url), mayComeForward: true, through: gate) } onCancel: { Self.shut(gate) }
            result = .success(effect)
        } catch { result = .failure(error) }
        page.withLock { if $0?.id == next.id { $0?.end = result } }
        _ = try result.get()
    }

    func open(_ request: OpenRequest, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect {
        if let page = try taken(for: request) {
            let end = page.at + HandsTiming.launch
            while ContinuousClock.now < end {
                try gate.check()
                switch self.page.withLock({ $0?.id == page.id ? $0?.end : nil }) {
                case let .success(effect)?:
                    self.page.withLock { $0 = nil }
                    return effect
                case .failure?: return try await openAnew(request, mayComeForward, gate)
                case nil: try await Task.sleep(for: Self.look)
                }
            }
        }
        return try await openAnew(request, mayComeForward, gate)
    }

    private static func shut(_ gate: InputGate) {
        do { try gate.stop(.app) } catch {
            // Only letting go of a key can fail, and it holds none.
        }
    }

    private func openAnew(_ request: OpenRequest, _ mayComeForward: Bool, _ gate: InputGate) async throws -> HandsEffect {
        page.withLock { $0 = nil }
        return try await apps.open(request, mayComeForward: mayComeForward, through: gate)
    }

    func focus(_ name: String, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect {
        try await apps.focus(name, mayComeForward: mayComeForward, through: gate)
    }

    func isInFront(_ request: OpenRequest) async -> Bool { await apps.isInFront(request) }
    func openAhead(_ address: String, mayBeSeen: Bool) async { await apps.openAhead(address, mayBeSeen: mayBeSeen) }

    /// Not once they have done something themselves: they may be in another tab by now.
    private func taken(for request: OpenRequest) throws -> Page? {
        let url: URL? = switch request {
        case let .link(url): url
        case let .app(name): try OpenRequest.site(named: name)
        case .folder: nil
        }
        guard let url, let page = page.withLock({ $0 }), page.address == Self.plain(url) else { return nil }
        let age = page.at.duration(to: .now)
        return age < Self.life && sinceUse() >= age ? page : nil
    }

    /// "https://www.overleaf.com/" is the same page as "https://overleaf.com".
    private static func plain(_ url: URL) -> String {
        let host = (url.host() ?? "").lowercased(), rest = [url.path(), url.query().map { "?" + $0 } ?? ""].joined()
        return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + (rest == "/" ? "" : rest)
    }
}
