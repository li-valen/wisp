import Foundation
import ImageIO
import LiveWatchCore
import WispHandsCore

/// Keeps one program, the picture that Claude had, and what there was to be seen, for whoever has to find out why a run went wrong. Off, unless a developer has named a
/// folder on this Mac: `defaults write com.valen.wisp reflexTrace <folder>`. It holds pictures of the screen, so nothing of it is ever sent anywhere.
final class ReflexTrace: @unchecked Sendable {  // everything mutable is guarded by `lock`
    private static let key = "reflexTrace", pause = 0.25, most = 240

    private let folder: URL, clock: any ReflexClock, begin: Double
    private let lock = NSLock()
    private var lines: [String], hasEnded = false

    init?(_ order: ReflexOrder, given: Data?, area: PixelRect, screen: ScreenFrame, eyes: any ReflexEyes, clock: any ReflexClock) {
        guard let path = UserDefaults.standard.string(forKey: Self.key), !path.isEmpty else { return nil }
        folder = URL(fileURLWithPath: path).appendingPathComponent(Date().formatted(.iso8601.timeSeparator(.omitted)))
        (self.clock, begin) = (clock, clock.now())
        lines = ["program: \(order.script)", "seconds: \(order.seconds)", "area: \(area)", "screen: \(screen.pixelWidth) x \(screen.pixelHeight), \(screen.frame)"]
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { return nil }
        if let given { try? given.write(to: folder.appendingPathComponent("given.jpg")) }
        Thread.detachNewThread { [weak self] in
            for _ in 0..<Self.most {
                guard let self, !lock.withLock({ self.hasEnded }) else { return }
                if let picture = eyes.newest { keep(picture, in: area) }
                Thread.sleep(forTimeInterval: Self.pause)
            }
        }
    }

    func note(_ what: String) { lock.withLock { lines.append("\(Int((clock.now() - begin) * 1_000)) ms: \(what)") } }

    func end(_ what: String) {
        note(what)
        lock.withLock {
            hasEnded = true
            try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("run.txt"), atomically: true, encoding: .utf8)
        }
    }

    private func keep(_ picture: ColorPicture, in area: PixelRect) {
        let file = folder.appendingPathComponent("\(Int((clock.now() - begin) * 1_000)).jpg")
        guard let image = picture.image(of: area), let out = CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(out, image, nil)
        CGImageDestinationFinalize(out)
    }
}
