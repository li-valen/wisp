import CoreGraphics
import Foundation
import ImageIO
import LiveWatchCore
@testable import ReflexCore
import WispHandsCore

/// Seconds since 1970, because Chrome says by that clock when it has drawn a picture.
struct WallClock: ReflexClock {
    func now() -> Double { Date().timeIntervalSince1970 }
    func sleep(until moment: Double) {
        let left = moment - now()
        if left > 0 { mach_wait_until(mach_absolute_time() + Self.ticks(left)) }
    }

    private static let timebase: mach_timebase_info_data_t = { var info = mach_timebase_info_data_t(); mach_timebase_info(&info); return info }()
    private static func ticks(_ seconds: Double) -> UInt64 { UInt64(seconds * 1e9 * Double(timebase.denom) / Double(timebase.numer)) }
}

/// Live pictures of the page: Chrome's screencast, 60 a second at most, each one a JPEG that has to be unpacked. That takes about as long as macOS needs to hand
/// over a picture of a window.
final class ChromeEyes: ReflexEyes, @unchecked Sendable {  // everything mutable is guarded by `came`
    private let chrome: Chrome, frame: PixelRect, clock = WallClock()
    private let came = NSCondition()
    private var latest: ColorPicture?, listeners: [@Sendable (ColorPicture) -> Void] = [], late: [Double] = []

    init(_ chrome: Chrome, frame: PixelRect) {
        (self.chrome, self.frame) = (chrome, frame)
        chrome.onEvent { [weak self] method, values in if method == "Page.screencastFrame" { self?.take(values) } }
    }

    /// Chrome leaves out pictures while it waits for an answer to the last one, also the very last, and then never sends what stands there. So something in the bar
    /// above the page changes with every picture, and what came of the page is only handed on if it is another one, as macOS does it.
    private static let heartbeat = """
    (() => { const dot = document.createElement('div'); dot.style.cssText = 'position:fixed;left:700px;top:2px;width:8px;height:8px;z-index:9'; document.body.append(dot);
    let n = 0; const beat = () => { dot.style.background = ++n % 2 ? '#c8c4c1' : '#dad6d3'; requestAnimationFrame(beat); }; beat(); return 0; })()
    """

    func start() {
        _ = chrome.value(Self.heartbeat)
        chrome.call("Page.startScreencast", ["format": "jpeg", "quality": 100, "everyNthFrame": 1])
        let limit = clock.now() + 3
        while newest == nil, clock.now() < limit { Thread.sleep(forTimeInterval: 0.005) }
    }

    private func take(_ values: [String: Any]) {
        guard let session = values["sessionId"] as? Int, let text = values["data"] as? String else { return }
        chrome.send("Page.screencastFrameAck", ["sessionId": session])
        let at = (values["metadata"] as? [String: Any])?["timestamp"] as? Double ?? clock.now()
        let last = newest
        // Chrome packs two at a time, and on a busy Mac the older one can come later: then a lamp that is out seems to be lit once more. macOS keeps them in order.
        if let last, at < last.at { return }
        guard let data = Data(base64Encoded: text), let picture = Self.picture(data, frame, at: at, serial: (last?.serial ?? 0) + 1) else { return }
        if let last, picture.isSame(as: last) { return }
        let hear = came.withLock { self.latest = picture; self.late.append(self.clock.now() - at); self.came.broadcast(); return self.listeners }
        hear.forEach { $0(picture) }
    }

    static func picture(_ jpeg: Data, _ frame: PixelRect, at: Double, serial: Int) -> ColorPicture? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return ColorPicture(image, whole: (image.width, image.height), frame: frame, at: at, serial: serial)
    }

    var newest: ColorPicture? { came.withLock { latest } }

    func next(after serial: Int, until moment: Double) -> ColorPicture? {
        came.lock()
        defer { came.unlock() }
        while (latest?.serial ?? 0) <= serial { if !came.wait(until: Date(timeIntervalSince1970: min(moment, 1e11))) { return nil } }
        return latest
    }

    func onPicture(_ hear: @escaping @Sendable (ColorPicture) -> Void) { came.withLock { listeners.append(hear) } }

    /// How old each picture was when it was there.
    var delays: [Double] { came.withLock { late } }
}

extension ColorPicture {
    func isSame(as other: ColorPicture) -> Bool { frame == other.frame && memcmp(pixel(frame.x, frame.y), other.pixel(frame.x, frame.y), frame.area * 4) == 0 }
}

/// The scene for a program: the page, and nothing of the person's.
struct ChromeOpener: ReflexOpening {
    let area: PixelRect, eyes: ChromeEyes
    func getReady() {}
    func open(_ place: ReflexPlace, _ way: ReflexWay) async throws -> ReflexScene { ReflexScene(area: area, eyes: eyes) }
}
