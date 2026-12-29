import WispModels

/// A ball right in front of a box, and glass before both. `away` moves the ball aside.
enum Pair {
    static let straight = Viewpoint(yaw: 0, pitch: 0)
    static let model = Model("Pair", seenFrom: straight, handles: ["away"], parts: [
        ModelPart("box", "box", .sage, [.box(.zero, Place(2, 2, 2))]), ModelPart("ball", "ball", .coral, moves: { .shifted(Place(2 * $0["away"], 0, 0)) }, [.ball(Place(0, 0, 1.5), radius: 0.5)]),
        ModelPart("pane", "pane", .glass, [.box(Place(0, 0, 2.5), Place(2.2, 1, 0.05))]),
    ])
}
