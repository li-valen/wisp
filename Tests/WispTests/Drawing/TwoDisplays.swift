import Foundation
import WispCore
@testable import Wisp

/// A laptop and a larger monitor to its right that hangs lower, with pictures scaled down as Wisp sends them.
@MainActor
enum TwoDisplays {
    static let laptop = Display(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 70, width: 1512, height: 879))
    static let monitor = Display(
        frame: CGRect(x: 1512, y: -300, width: 2560, height: 1440), visibleFrame: CGRect(x: 1512, y: -300, width: 2560, height: 1415)
    )
    static let all = [laptop, monitor]
    /// Displays on their own, for what depends on how much room there is.
    static let small = Display(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805))
    static let large = Display(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1415))
    static let laptopPicture = PixelSize(width: 1600, height: 1039), monitorPicture = PixelSize(width: 1600, height: 900)

    /// What a question is asked with, the screen with the pointer first.
    static func pictures(pointerOnMonitor: Bool = false) -> [CapturedScreen] {
        let screens = [(laptop, laptopPicture), (monitor, monitorPicture)]
        return (pointerOnMonitor ? screens.reversed() : screens).enumerated().map { index, screen in
            CapturedScreen(
                image: ScreenImage(jpeg: Data(), label: "", size: screen.1), displayFrame: screen.0.frame, hasCursor: index == 0
            )
        }
    }

    /// - Parameter windows: The numbers of those that a picture can be taken of alone.
    static func shots(windows: Set<Int> = []) -> [Shot] {
        [(laptop, laptopPicture), (monitor, monitorPicture)].map { display, size in
            let picture = SyntheticScreen.blank(size)
            return Shot(displayFrame: display.frame, hidesWisp: true, take: { picture }, takeWindow: { windows.contains($0) ? picture : nil })
        }
    }
}
