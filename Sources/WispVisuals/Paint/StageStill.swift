import CoreGraphics
import WispCanvas

/// The still picture of a stage for `InkSceneView`, which inks each thing in as its line arrives.
public struct StageStill: InkScene {
    public let reel: Reel
    public let paper: CGSize
    private let painters: [any StagePainter]

    public init(_ reel: Reel, paper: CGSize? = nil, painters: [any StagePainter]) {
        self.reel = reel
        self.paper = paper ?? StageRoom.paper(for: reel.stage.kind)
        self.painters = painters
    }

    public func groups(_ theme: CanvasTheme) -> [InkGroup] { StageScene(reel, paper: paper, theme: theme, painters: painters).still }

    /// The painters are the same for the whole life of the app.
    public static func == (first: StageStill, second: StageStill) -> Bool { first.reel == second.reel && first.paper == second.paper }
}
