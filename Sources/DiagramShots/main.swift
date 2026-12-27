import AppKit
import DiagramFixtures
import SwiftUI
import WispDiagram

/// `swift run -c release DiagramShots <outdir> [name]` renders every example to PNG at 2x, off screen.
@MainActor
struct Shots {
    static let wide = CGSize(width: 960, height: 600)
    let folder: URL
    let filter: String?

    func run() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for isDark in [false, true] {
            for fixture in DiagramFixture.all { try save(fixture.name, isDark, settled(fixture.diagram)) }
            for (fixture, id) in [(DiagramFixture.product, "p"), (.square, "d"), (.snake, "b")] {
                try save("\(fixture.name)-focus", isDark, settled(fixture.diagram.applying(.focus(id: id))))
            }
            try streaming(isDark)
        }
        try motion()
    }

    /// The last map of the square is on its way in.
    private func streaming(_ isDark: Bool) throws {
        let diagram = DiagramFixture.square.prefixes[9]
        let parts = Dictionary(uniqueKeysWithValues: diagram.maps.suffix(1).map { (DiagramPart.map($0.id), 0.18) })
        try save("streaming", isDark, layout(diagram), DiagramProgress(entering: parts))
    }

    /// The last object of a square at four moments of its entrance, with its two maps and the face.
    private func motion() throws {
        let laidOut = settled(DiagramFixture.square.diagram)
        let parts = [.object("d")] + laidOut.arrows.filter { $0.id.to == "d" }.map { DiagramPart.map($0.id) } + laidOut.faces.map { .face($0.id) }
        let sheet = VStack(spacing: 8) {
            ForEach([[0.12, 0.3], [0.5, 0.8]], id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { moment in
                        DiagramView(
                            laidOut: laidOut, progress: DiagramProgress(entering: Dictionary(uniqueKeysWithValues: parts.map { ($0, moment) })),
                            theme: .light
                        )
                    }
                }
            }
        }
        try write("motion-enter", sheet, scale: 1)
    }

    private func layout(_ diagram: Diagram) -> LaidOutDiagram {
        DiagramLayout.layout(diagram, in: Self.wide, typesetter: PlainTypesetter())
    }

    private func settled(_ diagram: Diagram) -> LaidOutDiagram { layout(diagram).settled() }

    private func save(_ name: String, _ isDark: Bool, _ laidOut: LaidOutDiagram, _ progress: DiagramProgress = .complete) throws {
        try write("\(name)-\(isDark ? "dark" : "light")", DiagramView(laidOut: laidOut, progress: progress, theme: isDark ? .dark : .light), scale: 2)
    }

    private func write(_ name: String, _ view: some View, scale: CGFloat) throws {
        if let filter, !name.contains(filter) { return }
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: folder.appendingPathComponent("\(name).png"))
        print("\(name).png \(image.width)x\(image.height)")
    }
}

let arguments = CommandLine.arguments
guard arguments.count > 1 else {
    print("usage: DiagramShots <outdir> [name]")
    exit(64)
}
do {
    try MainActor.assumeIsolated {
        try Shots(folder: URL(fileURLWithPath: arguments[1]), filter: arguments.count > 2 ? arguments[2] : nil).run()
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
