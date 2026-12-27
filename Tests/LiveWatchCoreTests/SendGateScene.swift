import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// What the tests of SendGate share, under one name so that nothing clashes with the tests of the other parts.
enum SendGateScene {
    /// Room for several parts, at 3 points to a pixel.
    static func large(id: CGDirectDisplayID = 1, x: Double = 0, y: Double = 0) -> LiveDisplay {
        LiveDisplay(id: id, pixelWidth: 640, pixelHeight: 400, frame: CGRect(x: x, y: y, width: 1920, height: 1200))
    }

    /// Random numbers that are the same in every run.
    struct Numbers: RandomNumberGenerator {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// A `MadeUpPicture`'s JPEG, read again: which frame, and which part of it.
    struct DrawnPart: Equatable {
        let serial: Int
        let part: PixelRect
        let pointer: String?
    }

    /// Says that exactly these areas are new, whatever the pictures show, so that large ones need not be compared.
    final class Told: PictureComparing, @unchecked Sendable {
        private let lock = NSLock()
        private var told: [PixelRect] = []

        var areas: [PixelRect] {
            get { lock.withLock { told } }
            set { lock.withLock { told = newValue } }
        }

        func areas(from old: GrayImage, to new: GrayImage) -> [PixelRect] { areas }
    }

    /// Takes its time on the test's clock, as a stream does that has fallen silent.
    struct SlowFrames: LiveFrames {
        let feed: FakeFeed
        let clock: any WatchClock

        var displays: [LiveDisplay] { feed.displays }
        func newest(of display: CGDirectDisplayID) -> LiveFrame? { feed.newest(of: display) }
        func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> { feed.arrivals(of: display) }

        func frame(
            of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant
        ) async throws -> LiveFrame {
            try await clock.sleep(until: clock.now + .milliseconds(50))
            return try await feed.frame(of: display, seenAfter: moment)
        }
    }

    /// Shows one frame whose JPEG cannot be made.
    struct BrokenFrames: LiveFrames {
        let frame: LiveFrame

        init(_ gray: GrayImage, on display: LiveDisplay = .madeUp(), at moment: ContinuousClock.Instant) {
            let picture = MadeUpPicture(serial: 1, error: .failed("no JPEG"))
            frame = LiveFrame(display: display, serial: 1, capturedAt: moment, gray: gray, picture: picture)
        }

        var displays: [LiveDisplay] { [frame.display] }
        func newest(of display: CGDirectDisplayID) -> LiveFrame? { frame }
        func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> { AsyncStream { $0.finish() } }

        func frame(
            of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant
        ) async throws -> LiveFrame { frame }
    }
}

extension SendGate {
    /// A new task: Claude has got these from the camera, the one with the pointer first, and now the live view begins.
    func begin(with frames: [LiveFrame], pointer: CGPoint, memory: PictureMemory = .kept) async {
        begin(memory: memory)
        let isUnderPointer = { (frame: LiveFrame) in frame.display.frame.contains(pointer) }
        let order = frames.filter(isUnderPointer) + frames.filter { !isUnderPointer($0) }
        _ = send(order.enumerated().map { .fromCamera($1.gray, of: $1.display.numbered($0 + 1)) })
        do { try await open(on: order.map(\.display.id)) } catch { XCTFail("\(error)") }
    }

    /// One turn: takes the pictures, and returns what Claude gets.
    func turn(of screen: Int?) async throws -> [HandsPicture] {
        send(try await pictures(of: screen))
    }
}

extension SendGateScene.DrawnPart {
    init?(_ picture: HandsPicture) {
        let text = String(decoding: picture.jpeg, as: UTF8.self)
        guard let match = text.wholeMatch(of: #/frame (\d+): (\d+),(\d+) (\d+)x(\d+)(?:, pointer (\S+))?/#),
              let serial = Int(match.1), let x = Int(match.2), let y = Int(match.3), let width = Int(match.4),
              let height = Int(match.5) else { return nil }
        self.init(
            serial: serial, part: PixelRect(x: x, y: y, width: width, height: height), pointer: match.6.map(String.init)
        )
    }
}
