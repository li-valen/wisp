import CoreGraphics
import Foundation

/// How a model stands and how it came there. A value without a clock: whoever shows it asks for the view at a time, and draws again for as long as it moves.
///
/// It turns by itself once, when it comes, so that one sees that it has a depth. After that only a hand turns it, and it stays where it is let go.
public struct Turning: Equatable, Sendable {
    /// In seconds, and in degrees.
    public static let arrival = 1.5, wayBack = 0.55, posing = 0.8
    static let swing = 52.0
    /// Degrees for each point of a drag.
    private static let pull = (across: 0.5, down: 0.38)
    /// Nobody gets lost under the ground or over the top.
    private static let pitches = -12.0 ... 80.0

    public let rest: Viewpoint
    private var from: Viewpoint, to: Viewpoint
    private var pose = (from: ModelPose.rest, to: ModelPose.rest)
    private var begun: TimeInterval, length: Double
    private var posedAt: TimeInterval = -.infinity
    /// Where the hand took hold of it.
    private var held: (view: Viewpoint, point: CGPoint)?

    /// - Parameter isStill: With Reduce Motion it is there at once, and nothing turns but by hand.
    public init(_ rest: Viewpoint, at now: TimeInterval, isStill: Bool) {
        (self.rest, to, begun, length) = (rest, rest, now, isStill ? 0 : Self.arrival)
        from = Viewpoint(yaw: rest.yaw - Self.swing, pitch: rest.pitch)
        self.isStill = isStill
    }

    private let isStill: Bool

    public static func == (a: Turning, b: Turning) -> Bool {
        a.from == b.from && a.to == b.to && a.pose == b.pose && a.begun == b.begun && a.posedAt == b.posedAt && a.held?.point == b.held?.point
    }

    public func view(at now: TimeInterval) -> Viewpoint {
        let part = Self.eased(length > 0 ? (now - begun) / length : 1)
        return Viewpoint(yaw: from.yaw + (to.yaw - from.yaw) * part, pitch: from.pitch + (to.pitch - from.pitch) * part)
    }

    public func pose(at now: TimeInterval) -> ModelPose {
        let part = Self.eased(isStill ? 1 : (now - posedAt) / Self.posing)
        let names = Set(pose.from.handles.keys).union(pose.to.handles.keys)
        func mixed(_ a: Double, _ b: Double) -> Double { a + (b - a) * part }
        return ModelPose(
            apart: mixed(pose.from.apart, pose.to.apart),
            handles: Dictionary(uniqueKeysWithValues: names.map { ($0, mixed(pose.from.handles[$0] ?? 0, pose.to.handles[$0] ?? 0)) })
        )
    }

    public func isMoving(at now: TimeInterval) -> Bool { held == nil && now < begun + length || !isStill && now < posedAt + Self.posing }

    // MARK: - What a hand does. Each returns the next state.

    public func grabbed(at point: CGPoint, _ now: TimeInterval) -> Turning {
        let view = view(at: now)
        var next = standing(view)
        next.held = (view, point)
        return next
    }

    /// The side that one has hold of goes with the hand.
    public func dragged(to point: CGPoint) -> Turning {
        guard let held else { return self }
        let pitch = held.view.pitch + (point.y - held.point.y) * Self.pull.down
        var next = standing(Viewpoint(yaw: held.view.yaw - (point.x - held.point.x) * Self.pull.across, pitch: min(max(pitch, Self.pitches.lowerBound), Self.pitches.upperBound)))
        next.held = held
        return next
    }

    public func letGo() -> Turning {
        var next = self
        next.held = nil
        return next
    }

    /// Back to where it stood at first, the short way around.
    public func returned(at now: TimeInterval) -> Turning {
        var next = letGo()
        let view = view(at: now)
        (next.from, next.to) = (Viewpoint(yaw: rest.yaw + (view.yaw - rest.yaw).remainder(dividingBy: 360), pitch: view.pitch), rest)
        (next.begun, next.length) = (now, isStill ? 0 : Self.wayBack)
        return next
    }

    /// Its parts move to where they are in this pose.
    public func posed(_ pose: ModelPose, at now: TimeInterval) -> Turning {
        var next = self
        (next.pose, next.posedAt) = ((self.pose(at: now), pose), now)
        return next
    }

    private func standing(_ view: Viewpoint) -> Turning {
        var next = self
        (next.from, next.to, next.length) = (view, view, 0)
        return next
    }

    /// Quick at first, and then it comes to rest.
    private static func eased(_ part: Double) -> Double { part >= 1 ? 1 : 1 - pow(1 - max(part, 0), 3) }
}
