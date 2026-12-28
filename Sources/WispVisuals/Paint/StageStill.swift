import WispCanvas

/// The still picture of a stage for `InkSceneView`, which inks each thing in as its line arrives.
public struct StageStill: InkScene {
    public let scene: StageScene

    public init(_ scene: StageScene) { self.scene = scene }

    /// There is only light paper, and the scene is painted for it.
    public func groups(_: CanvasTheme) -> [InkGroup] { scene.still }
}
