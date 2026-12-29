import CoreGraphics

/// What lies around the window of a reflex at one moment, by what macOS says about windows. Making one costs a millisecond, and asking it nothing.
public struct ReflexSurroundings: Equatable, Sendable {
    /// Why nothing may go out any more, wherever it goes.
    public let refusal: ReflexRefusal?
    /// What floats over the window, such as a notice in the corner. It counts only where something is clicked, and some of it lets clicks through.
    public let floating: [CGRect]

    public init(refusal: ReflexRefusal? = nil, floating: [CGRect] = []) { (self.refusal, self.floating) = (refusal, floating) }

    public func floats(over place: CGPoint) -> Bool { floating.contains { $0.contains(place) } }
}
