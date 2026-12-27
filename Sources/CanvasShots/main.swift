// Renders every fixture to PNG at 2x, without a window: swift run -c release CanvasShots <outdir>
import SwiftUI
import WispCanvas

@MainActor
struct Shots {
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

    func layout(_ fixture: BoardFixture) -> LaidOutBoard {
        let board = BoardLayout.layout(fixture.board, in: fixture.size)
        return fixture.isDone ? board.settled() : board
    }

    func boards() throws {
        for fixture in BoardFixture.all {
            let start = ContinuousClock.now
            let laidOut = layout(fixture)
            let time = ContinuousClock.now - start
            for (name, scheme) in Self.schemes {
                try save(BoardView(laidOut: laidOut, progress: 1).environment(\.colorScheme, scheme), as: "\(fixture.name)-\(name)")
            }
            print("\(fixture.name): scale \(laidOut.scale), first layout \(time)")
        }
    }

    func marks() throws {
        for (name, window, marks) in [
            ("marks-light", AnyView(FakeLightWindow()), MarkFixture.light), ("marks-dark", AnyView(FakeDarkWindow()), MarkFixture.dark),
        ] {
            // The marks get a layer of their own over a picture of the app, as they do on a real screen.
            let screen = Image(decorative: try image(of: window, name), scale: 2)
            try save(ZStack { screen; MarksView(marks: marks, size: MarkFixture.size, progress: 1) }, as: name)
        }
    }

    /// Moments of an arrival side by side, to check that no frame in between looks broken.
    func motion() throws {
        let laidOut = layout(.webRequest)
        let frames = try [0.15, 0.35, 0.6, 0.85].map { moment in
            Image(decorative: try image(of: BoardView(laidOut: laidOut, progress: moment), "motion"), scale: 2)
        }
        try save(Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow { frames[0]; frames[1] }
            GridRow { frames[2]; frames[3] }
        }.padding(12).background(Color.gray), as: "motion")
    }
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: CanvasShots <outdir>\n".utf8))
    exit(64)
}
do {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try MainActor.assumeIsolated {
        let shots = Shots(folder: folder)
        try shots.boards()
        try shots.marks()
        try shots.motion()
    }
} catch {
    FileHandle.standardError.write(Data("could not render: \(error)\n".utf8))
    exit(1)
}
