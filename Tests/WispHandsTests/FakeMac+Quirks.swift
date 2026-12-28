import CoreGraphics
import Foundation
import WispHandsCore
@testable import WispHands

/// What goes wrong now and then on a real Mac.
extension FakeMac {
    struct Quirks {
        /// The app of the task answers nothing for as long as something else is in front.
        var hangsBehind = false
        /// How long each item of a menu takes to answer, in seconds.
        var itemTime = 0.0
        /// The app that protects typing while it is in front, as some terminals do. No tap hears a key then.
        var protecting: String?
        /// An app that is asked to come forward says that it is busy, and does so after this time.
        var comesAfter: Double?
        /// Spotlight is open. It has the keyboard, and the app in front stays in front.
        var isSpotlightOpen = false
        /// What was typed there.
        var searched = ""
    }

    /// Holding the lock.
    var isTypingProtectedForAll: Bool {
        front.flatMap(focus).flatMap { items[$0]?.subrole } == "AXSecureTextField" || quirks.protecting != nil && front == quirks.protecting
    }

    var isHanging: Bool { lock.withLock { quirks.hangsBehind && place != nil && place?.app.name != front } }

    /// With three fingers, to an app in full screen. That is neither a key nor a click, and macOS only tells that the desktop has changed, and that a
    /// moment later.
    func personSwipes(to app: String, toldAfter seconds: Double = 0.08) {
        lock.withLock { bringForward(app) }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [self] in lock.withLock { touches.change = .now } }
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
