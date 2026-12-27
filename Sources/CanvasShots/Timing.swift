import SwiftUI
import WispCanvas

/// How long it takes from a parsed board to pixels in memory.
@MainActor
enum Timing {
    private static let rounds = 60

    enum Failure: Error { case noPixels, noTexture }

    static func run() throws {
        print("milliseconds, 2x pixels, median of \(rounds) with the worst in brackets")
        for fixture in BoardFixture.all {
            // The very first time also loads fonts and measures every text.
            let first = try time { try draw(fixture) }
            let layouts = samples { _ = fixture.laidOut() }
            let draws = try (0 ..< rounds).map { _ in try time { try draw(fixture) } }.sorted()
            print("\(name(fixture.name)) first time \(text(first))   layout \(summary(layouts))   layout and draw \(summary(draws))")
        }
        try marks()
    }

    private static func marks() throws {
        let screen = try Shots.image(of: FakeDarkWindow(), "screen")
        guard let jpeg = NSBitmapImageRep(cgImage: screen).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { throw Failure.noPixels }
        let textures = samples { _ = ScreenTexture(data: jpeg, size: MarkFixture.size) }
        guard let texture = ScreenTexture(data: jpeg, size: MarkFixture.size) else { throw Failure.noTexture }
        let view = MarksView(marks: MarkFixture.dark, size: MarkFixture.size, texture: texture, progress: 1)
        let draws = try (0 ..< rounds).map { _ in try time { try pixels(of: view) } }.sorted()
        print("\(name("screen map")) from the JPEG, once per question, off the main thread \(summary(textures))")
        print("\(name("8 marks")) place and draw \(summary(draws))")
    }

    private static func draw(_ fixture: BoardFixture) throws { try pixels(of: BoardView(laidOut: fixture.laidOut(), progress: 1)) }

    /// Reads the pixels, since an image may put off its drawing until somebody does.
    private static func pixels(of view: some View) throws {
        guard let data = try Shots.image(of: view, "time").dataProvider?.data, CFDataGetLength(data) > 0 else { throw Failure.noPixels }
    }

    private static func samples(_ work: () -> Void) -> [Double] { (0 ..< rounds).map { _ in time(work) }.sorted() }

    private static func time(_ work: () throws -> Void) rethrows -> Double {
        let start = ContinuousClock.now
        try work()
        let (seconds, attoseconds) = (ContinuousClock.now - start).components
        return Double(seconds) * 1000 + Double(attoseconds) / 1e15
    }

    private static func name(_ text: String) -> String { text.padding(toLength: 15, withPad: " ", startingAt: 0) }

    private static func summary(_ sorted: [Double]) -> String { "\(text(sorted[sorted.count / 2])) (\(text(sorted[sorted.count - 1])))" }

    private static func text(_ value: Double) -> String { String(format: "%.2f", value) }
}
