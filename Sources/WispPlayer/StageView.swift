import SwiftUI
import WispCanvas
import WispVisuals

/// A stage on its sheet of paper, with whatever plays on it. Use it where a `SheetView` would go. Its size never changes.
///
/// Clicks come from the card, through `StagePlayer.press(at:)`, because the paper is also there to be dragged.
public struct StageView: View {
    @ObservedObject private var player: StagePlayer
    private let showsPaper: Bool

    /// - Parameter showsPaper: False leaves the background to the view behind.
    public init(_ player: StagePlayer, showsPaper: Bool = true) { (self.player, self.showsPaper) = (player, showsPaper) }

    public var body: some View {
        let size = player.scene.size
        ZStack(alignment: .topLeading) {
            StillStage(player.scene, rest: player.rest, showsPaper: showsPaper, progress: nil)
            MovingScreenView(player: player).frame(width: size.width, height: size.height).allowsHitTesting(false).accessibilityHidden(true)
            StripAccess(player: player)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// A stage at rest, also for a picture without a window.
public struct StillStage: View {
    private let scene: StageScene
    private let rest: StagePlayer.Rest
    private let showsPaper: Bool
    private let progress: Double?

    /// - Parameter progress: A fixed moment of every arrival, for a still picture. Nil plays it live.
    public init(_ scene: StageScene, rest: StagePlayer.Rest = .init(), showsPaper: Bool = true, progress: Double? = 1) {
        (self.scene, self.rest, self.showsPaper, self.progress) = (scene, rest, showsPaper, progress)
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            BoardView(laidOut: scene.room.page.sheet, progress: progress, showsPaper: showsPaper).accessibilityHidden(true)
            InkSceneView(LitStage(scene: scene, lit: rest.lit), size: scene.size, progress: progress)
            InkSceneView(StripInk(strip: StageStrip(on: scene.room.page, face: rest.face, hovered: rest.hovered)), size: scene.size, progress: progress)
        }
        .frame(width: scene.size.width, height: scene.size.height, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([scene.reel.stage.title] + scene.parts.map(\.text)).filter { !$0.isEmpty }.joined(separator: ". "))
        .accessibilityAddTraits(.isImage)
    }
}

/// The finished picture with a highlighter behind what the voice points at. That goes under everything that can move, as it does during a
/// play, and each thing has its own, so that one fades while the next one comes.
struct LitStage: InkScene {
    let scene: StageScene
    let lit: String?

    func groups(_: CanvasTheme) -> [InkGroup] {
        let still = scene.still
        guard let lit else { return still }
        let place = still.firstIndex { scene.reel.movers.contains($0.id) || $0.id == "@slips" } ?? still.count
        return still[..<place] + [InkGroup(id: "@light " + lit, marks: scene.highlight(lit))] + still[place...]
    }
}

struct StripInk: InkScene {
    let strip: StageStrip

    func groups(_ theme: CanvasTheme) -> [InkGroup] {
        let marks = strip.marks(theme)
        return marks.isEmpty ? [] : [InkGroup(id: "@strip", marks: marks)]
    }
}

/// The buttons of the strip for VoiceOver, right where their ink is.
private struct StripAccess: View {
    let player: StagePlayer

    private static let step = 0.1

    var body: some View {
        let strip = player.strip
        ZStack(alignment: .topLeading) {
            Color.clear
            if player.isOffered {
                place(strip.frame(of: .play).isEmpty ? strip.frame : strip.frame(of: .play))
                    .accessibilityLabel(player.isOpen ? "Pause or go on" : player.playName)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { player.isOpen ? player.toggle() : player.play() }
                    .accessibilityAdjustableAction { player.move($0 == .increment ? Self.step : -Self.step) }
                    .accessibilityAction(named: "Change the speed") { player.changeSpeed() }
            }
        }
        .allowsHitTesting(false)
    }

    private func place(_ frame: CGRect) -> some View {
        Color.clear.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY).accessibilityElement()
    }
}
