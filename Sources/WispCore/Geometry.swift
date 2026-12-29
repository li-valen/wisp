import CoreGraphics
import Foundation

/// The size of an image in whole pixels.
public struct PixelSize: Equatable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

// MARK: - Image sizing

/// Computes the size Claude processes an image at, so a screenshot can be sent at exactly that size and the
/// coordinates that come back are pixels of the image that was sent.
public enum ImageSizing {
    /// Claude reads images in square patches with this edge, in pixels. One patch costs one visual token.
    private static let patchEdge = 28

    /// The largest size with the same aspect ratio that fits both limits, or `size` itself when it already fits.
    ///
    /// Edges are measured in whole patches, so a `maxEdge` that is not a multiple of 28 is effectively rounded down:
    /// 1600 allows 1596 pixels. A size without pixels is returned unchanged.
    public static func claudeSize(for size: PixelSize, maxEdge: Int = 2576, maxTokens: Int = 4784) -> PixelSize {
        guard size.width > 0, size.height > 0 else { return size }

        func fits(_ candidate: PixelSize) -> Bool {
            let columns = patches(covering: candidate.width)
            let rows = patches(covering: candidate.height)
            let maxPatches = maxEdge / patchEdge
            return columns <= maxPatches && rows <= maxPatches && columns * rows <= maxTokens
        }

        if fits(size) { return size }
        if size.height > size.width {
            let landscape = PixelSize(width: size.height, height: size.width)
            let resized = claudeSize(for: landscape, maxEdge: maxEdge, maxTokens: maxTokens)
            return PixelSize(width: resized.height, height: resized.width)
        }

        let aspect = Double(size.width) / Double(size.height)
        var widestFitting = 1
        var narrowestOversized = size.width
        while widestFitting + 1 < narrowestOversized {
            let middle = widestFitting + (narrowestOversized - widestFitting) / 2
            if fits(scaled(toWidth: middle, aspect: aspect)) {
                widestFitting = middle
            } else {
                narrowestOversized = middle
            }
        }
        return scaled(toWidth: widestFitting, aspect: aspect)
    }

    private static func patches(covering length: Int) -> Int {
        (length - 1) / patchEdge + 1
    }

    /// Exact halves go to the even neighbor, as they do on Claude's side. Ordinary rounding can be one pixel off.
    private static func scaled(toWidth width: Int, aspect: Double) -> PixelSize {
        let height = Int((Double(width) / aspect).rounded(.toNearestOrEven))
        return PixelSize(width: width, height: max(height, 1))
    }
}

// MARK: - Coordinate mapping

/// Converts a pixel in a screenshot to a point on the desktop.
public enum CoordinateMapper {
    /// - Parameters:
    ///   - x: Pixels from the left edge of `image`.
    ///   - y: Pixels from the top edge of `image`.
    ///   - image: The size of the image Claude saw.
    ///   - displayFrame: The captured display in AppKit global coordinates. Displays left of or below the primary one
    ///     have negative origins.
    /// - Returns: An AppKit global point (bottom-left origin) that `displayFrame` always contains. Points outside the
    ///   image are clamped to its edge. The center of the display stands in for an axis that has no usable value.
    public static func globalPoint(x: Double, y: Double, image: PixelSize, displayFrame: CGRect) -> CGPoint {
        let across = fraction(of: x, in: image.width)
        let down = fraction(of: y, in: image.height)
        return CGPoint(
            x: held(displayFrame.minX + across * displayFrame.width, from: displayFrame.minX, to: displayFrame.maxX),
            y: held(displayFrame.maxY - down * displayFrame.height, from: displayFrame.minY, to: displayFrame.maxY)
        )
    }

    private static func fraction(of position: Double, in length: Int) -> Double {
        guard length > 0, !position.isNaN else { return 0.5 }
        return min(max(position / Double(length), 0), 1)
    }

    /// Keeps a value inside a half-open range. `CGRect.contains` excludes the far edges, and a point sitting exactly on
    /// one can belong to the neighboring display, so the far edge becomes the closest value below it.
    private static func held(_ value: CGFloat, from lower: CGFloat, to upper: CGFloat) -> CGFloat {
        max(min(value, upper.nextDown), lower)
    }
}

// MARK: - Flight path

/// The curved route the companion takes between two points.
///
/// Uses AppKit coordinates (y grows upward). `t` is the fraction of the flight that has elapsed, from 0 to 1, not
/// seconds: pass `elapsed / duration`. Easing is already applied, so drive `t` linearly.
public struct FlightPath: Equatable, Sendable {
    private static let pointsPerSecond = 900.0
    private static let durationRange = 0.45...1.25
    private static let arcHeightPerPoint = 0.12
    private static let maxArcHeight = 48.0

    /// How long the flight should take, in seconds. Always positive.
    public let duration: Double

    private let start: CGPoint
    private let end: CGPoint
    private let distance: Double
    /// Direction of the straight line from start to end, in radians.
    private let heading: Double
    /// Height of the arc at its middle. Positive bows to the left of the heading, negative to the right.
    private let arcHeight: Double
    /// For one that began in the middle of another flight: how far that would have gone in all the time of this one.
    private let push: CGVector?

    /// - Parameter limit: The longest it may take, in seconds, for a flight that something waits for.
    public init(from start: CGPoint, to end: CGPoint, within limit: Double = .infinity) {
        let deltaX = Double(end.x - start.x)
        let deltaY = Double(end.y - start.y)
        let distance = hypot(deltaX, deltaY)
        let height = min(distance * Self.arcHeightPerPoint, Self.maxArcHeight)

        self.start = start
        self.end = end
        self.distance = distance
        self.heading = atan2(deltaY, deltaX)
        // Left of a rightward heading is up, and so is right of a leftward one: the arc never sags.
        self.arcHeight = deltaX < 0 ? -height : height
        self.duration = min(
            max(distance / Self.pointsPerSecond, Self.durationRange.lowerBound),
            Self.durationRange.upperBound,
            limit
        )
        self.push = nil
    }

    /// Goes on from the middle of a flight, as fast as that was there, and ends in another place. So nothing jumps when an aim changes on the way.
    /// - Parameters:
    ///   - velocity: Of the companion at `start`, in points per second.
    ///   - duration: In seconds, more than zero.
    public init(from start: CGPoint, at velocity: CGVector, to end: CGPoint, lasting duration: Double) {
        (self.start, self.end, self.duration) = (start, end, duration)
        let (deltaX, deltaY) = (Double(end.x - start.x), Double(end.y - start.y))
        (distance, heading, arcHeight) = (hypot(deltaX, deltaY), atan2(deltaY, deltaX), 0)
        push = CGVector(dx: velocity.dx * duration, dy: velocity.dy * duration)
    }

    /// The position after the fraction `t` of the flight. Exactly the endpoints at 0 and 1.
    public func point(at t: Double) -> CGPoint {
        let progress = Self.eased(t)
        let remaining = 1 - progress
        let offset = 4 * arcHeight * progress * remaining
        let (straight, drift) = (CGPoint(x: remaining * start.x + progress * end.x, y: remaining * start.y + progress * end.y), Self.drift(t))
        return CGPoint(
            x: straight.x - offset * sin(heading) + drift * (push?.dx ?? 0),
            y: straight.y + offset * cos(heading) + drift * (push?.dy ?? 0)
        )
    }

    /// The direction of travel in radians: 0 points right and positive turns counterclockwise.
    ///
    /// Changes smoothly over a flight, so it may go past half a turn instead of wrapping around. In a view whose y axis
    /// points down, negate it.
    public func angle(at t: Double) -> Double {
        guard distance > 0 else { return 0 }
        guard push == nil else { return heading }
        let climb = 4 * arcHeight * (1 - 2 * Self.eased(t))
        return heading + atan2(climb, distance)
    }

    /// How much of the push is still felt. It is all of the speed at the beginning, and nothing of it is left at the end.
    private static func drift(_ t: Double) -> Double {
        guard !t.isNaN else { return 0 }
        let clamped = min(max(t, 0), 1)
        return clamped * (1 - clamped) * (1 - clamped)
    }

    /// Smoothstep: slow at both ends, fastest in the middle.
    private static func eased(_ t: Double) -> Double {
        guard !t.isNaN else { return 0 }
        let clamped = min(max(t, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }
}
