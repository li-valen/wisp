/// From where a model is seen, in degrees. The light stays with whoever looks, as it does on a desk.
public struct Viewpoint: Equatable, Sendable {
    /// Around the upright axis. At 0 one looks at it from the front, and at 90 from its right.
    public var yaw: Double
    /// From above.
    public var pitch: Double

    public init(yaw: Double, pitch: Double) { (self.yaw, self.pitch) = (yaw, pitch) }
}
