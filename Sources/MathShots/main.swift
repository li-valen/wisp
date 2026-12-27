import AppKit
import SwiftUI
import WispMath

/// `swift run -c release MathShots <outdir> [name]` renders every fixture to PNG at 2x, off screen.
/// `swift run -c release MathShots cold` prints how long a first use holds up the main thread.
@MainActor
struct Shots {
    nonisolated static let wide = CGSize(width: 960, height: 600)
    let folder: URL
    let filter: String?

    func run() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (theme, suffix) in [(MathTheme.light, "light"), (.dark, "dark")] {
            for fixture in Fixture.all { try save("\(fixture.name)-\(suffix)", fixture.board, theme) }
            try save("projection-focus-\(suffix)", Fixture.projection.board.focusing("3"), theme)
            try save("streaming-\(suffix)", Fixture.projection.board, theme, isSettled: false)
            try save("narrow-\(suffix)", Fixture.projection.board, theme, size: CGSize(width: 420, height: 760))
            try save("text-\(suffix)", Labels(theme: theme))
        }
    }

    private func save(_ name: String, _ board: MathBoard, _ theme: MathTheme, isSettled: Bool = true, size: CGSize = wide) throws {
        try save(name, MathBoardView(laidOut: MathBoardLayout.layout(board, in: size, isSettled: isSettled, theme: theme), theme: theme, isStill: true))
    }

    private func save(_ name: String, _ view: some View) throws {
        if let filter, !name.contains(filter) { return }
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: folder.appendingPathComponent("\(name).png"))
        print("\(name).png \(image.width)x\(image.height)")
    }
}

/// Inline math in blocks like those of the other boards.
private struct Labels: View {
    let theme: MathTheme
    private static let texts = [
        "$T$ is injective", #"$\ker T = \{0\}$"#, #"Every $v \in V$ is a unique sum $\sum_i c_i e_i$"#, #"Pick $\varphi \colon G \to H$ with $\ker \varphi \trianglelefteq G$"#,
        #"$V \otimes W$, not $V \times W$"#, #"Is $\frac{a}{b} \in \mathbb{Z}$?"#, "It costs $5, not $10", #"$\begin{pmatrix} 0 & 1 \\ 1 & 0 \end{pmatrix}$ swaps $x$ and $y$"#, #"A broken $\frac{a}{$ stays readable"#,
    ]

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                cg.setFillColor(theme.paper.cgColor)
                cg.fill(CGRect(origin: .zero, size: size))
                for (index, text) in Self.texts.enumerated() {
                    let block = MathText.block(text, MathTypeface(size: 27), width: 250, isBalanced: true)
                    let corner = CGPoint(x: 24 + CGFloat(index % 3) * 310, y: 24 + CGFloat(index / 3) * 160)
                    let isLoud = index % 4 == 1
                    cg.setFillColor((isLoud ? theme.accent : theme.ink).cgColor)
                    let box = CGRect(origin: corner, size: block.size).insetBy(dx: -16, dy: -13).offsetBy(dx: 16, dy: 13)
                    cg.addPath(CGPath(roundedRect: box, cornerWidth: 10, cornerHeight: 10, transform: nil))
                    cg.fillPath()
                    block.draw(in: cg, at: CGPoint(x: corner.x + 16, y: corner.y + 13), isLoud ? theme.onAccent : theme.paper)
                }
            }
        }
        .frame(width: 960, height: 500)
    }
}

/// What a first use costs the main thread of an app that already shows text, and how long the font takes beside it.
@MainActor
private func printColdStart() async {
    let faces = [NSFont.Weight.bold, .heavy, .black].map { NSFont.systemFont(ofSize: 20, weight: $0, width: .condensed) }
    for face in faces { _ = NSAttributedString(string: "Already on screen", attributes: [.font: face]).size() }
    let (clock, ink) = (ContinuousClock(), MathTint(0x2A1A2E))
    let start = clock.now
    let asked = clock.measure { _ = MathRenderer.drawing(#"\ker T = 0"#, size: 40, color: ink) }
    let board = clock.measure { _ = MathBoardLayout.layout(Fixture.projection.board, in: Shots.wide) }
    await MathRenderer.warmUp()
    print("cold, main thread held: formula \(asked), whole board \(board). Font ready after \(clock.now - start)")
    let line = clock.measure { _ = MathRenderer.drawing(#"(T - \lambda I)^k v = \sum_{j=0}^{k} \binom{k}{j} T^j v"#, size: 40, color: ink) }
    let real = clock.measure { _ = MathBoardLayout.layout(Fixture.projection.board, in: Shots.wide) }
    print("warm: a new line \(line), a new board \(real)")
}

let arguments = CommandLine.arguments
guard arguments.count > 1 else {
    print("usage: MathShots <outdir> [name] | cold")
    exit(64)
}
if arguments[1] == "cold" {
    await printColdStart()
} else {
    await MathRenderer.warmUp()
    do {
        try Shots(folder: URL(fileURLWithPath: arguments[1]), filter: arguments.count > 2 ? arguments[2] : nil).run()
    } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
}
