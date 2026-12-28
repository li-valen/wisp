import WispVisuals

/// Signs that say yes, no or perhaps.
extension Stamp {
    static let check = Stamp(110, .sage, [.shape(Route.soft([(6, 56), (20, 41), (43, 63), (90, 7), (105, 21), (44, 93)], 4), .accent)])

    static let cross = Stamp(100, .coral, [
        .shape(Route.soft([(20, 6), (50, 35), (80, 6), (94, 20), (65, 50), (94, 80), (80, 94), (50, 65), (20, 94), (6, 80), (35, 50), (6, 20)], 4), .accent),
    ])

    static let question = Stamp(70, .lilac, [
        .shape(Route.band(Route.smooth([(13, 30), (17, 16), (34, 9), (51, 16), (56, 30), (50, 43), (38, 52), (35, 70)]), 7), .accent),
        .shape(Route.round(35, 89, 8.5), .accent),
    ])
}
