import CoreGraphics
import Foundation
import WispHandsCore
@testable import WispHands

/// What goes wrong now and then on a real Mac.
extension FakeMac {
    struct Quirks {
        /// How long each item of a menu takes to answer, in seconds.
        var itemTime = 0.0
    }

    /// With three fingers, to an app in full screen. That is neither a key nor a click, and macOS only tells that the desktop has changed.
    func personSwipes(to app: String) {
        lock.withLock {
            touches.change = .now
            bringForward(app)
        }
    }
}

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
