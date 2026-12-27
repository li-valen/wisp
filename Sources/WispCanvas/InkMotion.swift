import CoreGraphics
import Foundation

/// A drawing over time: what is on it, when each element arrived, where it was before, and what is on its way out.
/// Immutable. `receiving` returns the next state.
struct InkMotion: Sendable {
    private struct Leaving {
        let element: InkElement
        let pose: InkPose
        let since: Date
    }

    static let glide: TimeInterval = 0.24
    static let exit: TimeInterval = 0.14
    private static let waitStep: TimeInterval = 0.014
    /// After this long nothing moves, so the clock can stop.
    static let longest = max(CanvasTheme.arrival + CanvasTheme.longestWait, glide)

    let elements: [InkElement]
    /// Counts changes, to tell one state from the next.
    let version: Int
    let isSettled: Bool
    private let births: [InkElement.Key: Date]
    private let origins: [InkElement.Key: InkPose]
    private let movedAt: Date
    private let leaving: [Leaving]

    init() { self.init(elements: [], version: 0, isSettled: true, births: [:], origins: [:], movedAt: .distantPast, leaving: []) }

    private init(
        elements: [InkElement], version: Int, isSettled: Bool, births: [InkElement.Key: Date], origins: [InkElement.Key: InkPose],
        movedAt: Date, leaving: [Leaving]
    ) {
        self.elements = elements
        self.version = version
        self.isSettled = isSettled
        self.births = births
        self.origins = origins
        self.movedAt = movedAt
        self.leaving = leaving
    }

    /// New elements start to arrive, known ones glide from wherever they are now, and missing ones fade out.
    func receiving(_ next: [InkElement], at now: Date) -> InkMotion {
        let known = Dictionary(elements.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(next.map(\.key))
        var wait: TimeInterval = 0
        var births: [InkElement.Key: Date] = [:]
        var origins: [InkElement.Key: InkPose] = [:]
        for element in next {
            if let old = known[element.key] {
                births[element.key] = self.births[element.key]
                origins[element.key] = pose(of: old, at: now) ?? old.pose
            } else {
                births[element.key] = now.addingTimeInterval(min(wait, CanvasTheme.longestWait))
                origins[element.key] = element.host.flatMap { known[$0] }.map { pose(of: $0, at: now) ?? $0.pose }
                wait += Self.waitStep
            }
        }
        let gone = elements.filter { !kept.contains($0.key) }.map { Leaving(element: $0, pose: pose(of: $0, at: now) ?? $0.pose, since: now) }
        let going = leaving.filter { now.timeIntervalSince($0.since) < Self.exit }
        return InkMotion(
            elements: next, version: version + 1, isSettled: false, births: births, origins: origins, movedAt: now, leaving: going + gone
        )
    }

    /// The same drawing at rest.
    func settled() -> InkMotion {
        InkMotion(
            elements: elements, version: version, isSettled: true, births: births, origins: [:], movedAt: movedAt, leaving: []
        )
    }

    func draw(in context: CGContext, at now: Date, isFade: Bool) {
        guard !isSettled else { return elements.forEach { $0.draw(in: context, .init()) } }
        for item in leaving {
            let part = max(0, min(1, now.timeIntervalSince(item.since) / Self.exit))
            let host = elements.first { $0.key == item.element.host }
            item.element.draw(in: context, .init(opacity: 1 - part, pose: host.map { pose(of: $0, at: now) ?? $0.pose } ?? item.pose))
        }
        for element in elements {
            let pose = isFade ? nil : pose(of: element, at: now)
            element.draw(in: context, .init(progress: progress(of: element.key, at: now), pose: pose, isFade: isFade))
        }
    }

    /// How much of an element has arrived, from 0 to 1.
    func progress(of key: InkElement.Key, at now: Date) -> CGFloat {
        guard !isSettled, let birth = births[key] else { return 1 }
        return max(0, min(1, now.timeIntervalSince(birth) / CanvasTheme.arrival))
    }

    /// Nil when the element is where it belongs.
    func pose(of element: InkElement, at now: Date) -> InkPose? {
        guard !isSettled, let origin = origins[element.key] else { return nil }
        let part = max(0, min(1, now.timeIntervalSince(movedAt) / Self.glide))
        guard part < 1 else { return nil }
        let isStill = !element.isLine && origin.frame == element.frame
        return isStill ? nil : element.pose.mixed(from: origin, by: InkElement.eased(part))
    }
}
