import SwiftUI
import WispCanvas

/// Planes at the start, half way and at the end.
extension MathShots {
    private static let size = CGSize(width: 660, height: 560)
    private static let moments = [0, 0.5, 1]

    static let planes: [(name: String, reply: String)] = [
        ("eigen", "@board plane \"What $A$ does to the plane\"\n@vector 1 2 \"v\"\n@matrix 2 1 1 3\n@focus eigen"),
        ("shear", "@board plane \"A shear\"\n@matrix 1 1 0 1"),
        ("rotation", "@board plane \"A quarter turn\"\n@vector 2 1 \"v\"\n@matrix 0 -1 1 0"),
        ("reflection", "@board plane \"A reflection swaps the axes\"\n@matrix 0 1 1 0\n@focus area"),
        ("projection", "@board plane \"Down to a line\"\n@vector 2 1 \"v\"\n@matrix 1/2 1/2 1/2 1/2\n@focus kernel"),
        ("nilpotent", "@board plane \"Twice, and nothing is left\"\n@matrix 0 1 0 0"),
        ("spiral", "@board plane \"Turning and growing\"\n@matrix 1 -1 1 1\n@focus basis"),
        ("limit", "@board plane \"As far as it goes\"\n@vector 3 -2 \"v\"\n@matrix 20 20 20 -20"),
        // Not among the eight that a test looks at, and just as much in need of a look.
        ("identity", "@board plane \"Nothing happens\"\n@matrix 1 0 0 1"),
        ("zero", "@board plane \"Everything goes\"\n@vector 1 2 \"v\"\n@matrix 0 0 0 0"),
        ("fractions", "@board plane \"Fractions stay fractions\"\n@matrix 1/2 1/3 1/4 1/5"),
        ("decimals", "@board plane \"An eighth of a turn\"\n@matrix 0.70710678 -0.70710678 0.70710678 0.70710678"),
        ("crowded", "@board plane \"Four vectors at once\"\n@vector 1 2 \"v\"\n@vector -2 1 \"w\"\n@vector 2 -1 \"$u_1$\"\n@vector -1 -2 \"rain today\"\n@matrix 2 1 -1 1/2\n@focus v"),
        ("stretch", "@board plane \"Two factors\"\n@matrix 2 0 0 1/2"),
        ("steep", "@board plane \"Thin, and still all of it\"\n@matrix 2 5 1 3"),
        ("lean", "@board plane \"A steep shear\"\n@matrix 1 5 0 1"),
        ("tiny", "@board plane \"Twenty times smaller\"\n@matrix 1/20 0 0 1/20"),
        ("roots", "@board plane \"Two factors with roots\"\n@vector 1 0 \"e1\"\n@matrix 5 2 2 1\n@focus e1"),
        ("half-turn", "@board plane \"Half a turn\"\n@vector 2 1 \"v\"\n@matrix -1 0 0 -1"),
        ("together", "@board plane \"Both on one point\"\n@matrix 1 1 1 1"),
        ("rounded", "@board plane \"Rounded, and it says so\"\n@vector 1/3 2 \"v\"\n@matrix 0.5 0.3 0.2 0.1"),
    ]

    func planes() throws {
        for (name, reply) in Self.planes {
            let fixture = MathFixture(name: name, size: Self.size, reply: reply)
            let laidOut = fixture.laidOut()
            print("plane-\(name): again \(ContinuousClock().measure { for _ in 0 ..< 20 { _ = fixture.laidOut() } } / 20)")
            let frames = try Self.moments.map { moment in
                Image(decorative: try image(of: SheetView(laidOut: laidOut, progress: moment), name), scale: 2)
            }
            try save(HStack(spacing: 12) { ForEach(frames.indices, id: \.self) { frames[$0] } }.padding(12).background(Color.gray), as: "plane-\(name)")
        }
        for (name, size) in [("narrow", CGSize(width: 380, height: 700)), ("wide", CGSize(width: 900, height: 560))] {
            let laidOut = MathFixture(name: name, size: size, reply: Self.planes[0].reply).laidOut()
            try save(SheetView(laidOut: laidOut, progress: 1), as: "plane-eigen-\(name)")
        }
    }
}
