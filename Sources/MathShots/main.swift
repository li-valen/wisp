// Renders every math fixture to PNG at 2x, without a window: swift run -c release MathShots <outdir>
import SwiftUI
import WispCanvas
import WispMath

@MainActor
struct MathShots {
    let folder: URL
    static let schemes: [(name: String, scheme: ColorScheme)] = [("light", .light), ("dark", .dark)]

    enum Failure: Error { case render(String) }

    func image(of view: some View, _ name: String) throws -> CGImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { throw Failure.render(name) }
        return image
    }

    func save(_ view: some View, as name: String) throws {
        let image = try image(of: view, name)
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Failure.render(name) }
        try data.write(to: folder.appendingPathComponent(name + ".png"))
    }

    func boards() throws {
        for fixture in MathFixture.all {
            let start = ContinuousClock.now
            let laidOut = fixture.laidOut()
            let first = ContinuousClock.now - start
            let again = ContinuousClock().measure { for _ in 0 ..< 20 { _ = fixture.laidOut() } } / 20
            var pictures: [Duration] = []
            for (name, scheme) in Self.schemes {
                let view = SheetView(laidOut: laidOut, progress: 1).environment(\.colorScheme, scheme)
                pictures += try (0 ..< 2).map { _ in try ContinuousClock().measure { _ = try image(of: view, fixture.name) } }
                try save(view, as: "\(fixture.name)-\(name)")
            }
            print("\(fixture.name): \(Int(laidOut.size.width)) x \(Int(laidOut.size.height)), \(type(of: laidOut)), first layout \(Self.milliseconds(first)), again \(Self.milliseconds(again)); "
                + "first picture \(Self.milliseconds(pictures[0])), again \(Self.milliseconds(pictures[1]))")
        }
    }

    private static func milliseconds(_ time: Duration) -> String { String(format: "%.2f ms", time / .milliseconds(1)) }

    /// The size of the math, to see that nothing gets too small to read.
    private func type(of sheet: LaidOutSheet) -> String {
        switch sheet {
        case .ink: return "the engine's type"
        case let .lines(board): return String(format: "formulas at %.0f pt", board.em)
        case let .diagram(board): return String(format: "labels on maps at %.1f pt", board.scale * LaidOutDiagram.labelSize)
        case .plane: return "a plane"
        case let .text(board): return String(format: "words at %.1f pt", board.em)
        }
    }

    /// Moments of an arrival side by side, to check that no frame in between looks broken.
    func motion() throws {
        for (fixture, scheme) in [(MathFixture.rankNullity, ColorScheme.light), (.firstIsomorphism, .dark)] {
            let laidOut = fixture.laidOut()
            let frames = try [0.15, 0.35, 0.6, 0.85].map { moment in
                Image(decorative: try image(of: SheetView(laidOut: laidOut, progress: moment).environment(\.colorScheme, scheme), "motion"), scale: 2)
            }
            try save(Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow { frames[0]; frames[1] }
                GridRow { frames[2]; frames[3] }
            }.padding(12).background(Color.gray), as: "motion-\(fixture.name)")
        }
    }

    /// Marks over a page of notes, with math in their labels.
    func marks() throws {
        for (name, scheme) in Self.schemes {
            let page = NotesPage().environment(\.colorScheme, scheme)
            try save(ZStack(alignment: .topLeading) { page; MarksView(marks: NotesPage.marks, size: NotesPage.size, progress: 1) }, as: "marks-\(name)")
        }
    }
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: MathShots <outdir>\n".utf8))
    exit(64)
}
do {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let clock = ContinuousClock()
    let start = clock.now
    await SheetLayout.warmUp()
    print("warm-up in the background: \(clock.now - start)")
    let shots = MathShots(folder: folder)
    try shots.boards()
    try shots.motion()
    try shots.planes()
    try shots.marks()
} catch {
    FileHandle.standardError.write(Data("could not render: \(error)\n".utf8))
    exit(1)
}
