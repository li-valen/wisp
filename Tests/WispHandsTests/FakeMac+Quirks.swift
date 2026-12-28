import CoreGraphics
import Foundation
import WispHandsCore
@testable import WispHands

/// Pictures of a `FakeMac`, whose person may do something while they are taken.
struct MacCamera: PictureTaking {
    let mac: FakeMac
    /// Runs after a picture of a whole screen was taken.
    let onPicture: FakeMac.Action

    func pictures(of screen: Int?) -> [HandsPicture] {
        defer { onPicture(mac) }
        return NoCamera.pictures
    }

    func pictures(of screen: Int, only window: Int) -> [HandsPicture] { NoCamera().pictures(of: screen, only: window) }
}
