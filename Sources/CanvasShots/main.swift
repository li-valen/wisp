// Renders every fixture to PNG at 2x, without a window: swift run -c release CanvasShots <outdir> [<contact.png>]
// Times layout and first draw:                          swift run -c release CanvasShots --time
import SwiftUI
import WispCanvas

@MainActor
struct Shots {
    let folder: URL
    static let schemes: [(name: String, scheme: ColorScheme)] = [("light", .light), ("dark", .dark)]

    enum Failure: Error { case render(String) }

    static func image(of view: some View, _ name: String) throws -> CGImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { throw Failure.render(name) }
        return image
    }

    func save(_ view: some View, as name: String) throws { try Self.write(try Self.image(of: view, name), as: name, to: folder) }

    static func write(_ image: CGImage, as name: String, to folder: URL) throws {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Failure.render(name) }
        try data.write(to: folder.appendingPathComponent(name + ".png"))
    }

    func read(_ name: String) throws -> CGImage {
        let file = try Data(contentsOf: folder.appendingPathComponent(name + ".png"))
        guard let image = NSBitmapImageRep(data: file)?.cgImage else { throw Failure.render(name) }
        return image
    }

    func boards() throws {
        for fixture in BoardFixture.all {
            let laidOut = fixture.laidOut()
            for (name, scheme) in Self.schemes {
                try save(BoardView(laidOut: laidOut, progress: 1).environment(\.colorScheme, scheme), as: "\(fixture.name)-\(name)")
            }
            let type = (CanvasTheme.smallestType * laidOut.scale * 10).rounded() / 10
            print("\(fixture.name): \(Int(laidOut.size.width)) x \(Int(laidOut.size.height)), scale \(laidOut.scale), smallest type \(type) pt")
        }
    }

    /// Moments of an arrival side by side, to check that no frame in between looks broken.
    func motion() throws {
        let laidOut = BoardFixture.webRequest.laidOut()
        for (name, scheme) in Self.schemes {
            let frames = try [0.1, 0.25, 0.5, 0.85].map { moment in
                Image(decorative: try Self.image(of: BoardView(laidOut: laidOut, progress: moment).environment(\.colorScheme, scheme), "motion"), scale: 2)
            }
            try save(Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow { frames[0]; frames[1] }
                GridRow { frames[2]; frames[3] }
            }.padding(12).background(Color.gray), as: "motion-\(name)")
        }
    }

    /// The dense board where it is hardest to read: on a whole 13 inch screen, at its true size.
    func laptop() throws {
        let laidOut = BoardFixture.dense.laidOut()
        for (name, scheme) in Self.schemes {
            let screen = BoardFixture.laptop
            let app = scheme == .dark ? AnyView(FakeDarkWindow()) : AnyView(FakeLightWindow())
            let window = Image(decorative: try Self.image(of: app, name), scale: 2).resizable().frame(width: screen.width, height: screen.width * 760 / 1200)
            try save(ZStack {
                window.frame(width: screen.width, height: screen.height, alignment: .top).background(Color(white: scheme == .dark ? 0.06 : 0.8)).clipped()
                BoardView(laidOut: laidOut, progress: 1).compositingGroup().shadow(color: .black.opacity(0.3), radius: 24, y: 10)
            }.environment(\.colorScheme, scheme), as: "laptop-13-\(name)")
        }
    }
}

extension BoardFixture {
    func laidOut() -> LaidOutBoard {
        let laidOut = BoardLayout.layout(board, preferring: size, upTo: room)
        return isDone ? laidOut.settled() : laidOut.growing()
    }
}

do {
    guard (2 ... 3).contains(CommandLine.arguments.count) else {
        FileHandle.standardError.write(Data("usage: CanvasShots <outdir> [<contact.png>] | --time\n".utf8))
        exit(64)
    }
    try MainActor.assumeIsolated {
        guard CommandLine.arguments[1] != "--time" else { return try Timing.run() }
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let shots = Shots(folder: folder)
        try shots.boards()
        try shots.marks()
        try shots.motion()
        try shots.laptop()
        if CommandLine.arguments.count == 3 { try shots.contact(at: URL(fileURLWithPath: CommandLine.arguments[2])) }
    }
} catch {
    FileHandle.standardError.write(Data("could not render: \(error)\n".utf8))
    exit(1)
}
