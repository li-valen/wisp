import Foundation
import WispCanvas

/// One mark for the companion to draw, on the desktop in AppKit global coordinates.
struct PenJob: Equatable {
    let pen: MarkPen
    /// Where it stands afterwards, and how far its tip leans clockwise from straight up.
    let rest: CGPoint
    let lean: Double
    /// The longest flight there, in seconds.
    let limit: TimeInterval
}

extension Drawings {
    /// A point has no stroke, and its label comes with the companion.
    static let pointTime: TimeInterval = 0.6
}
