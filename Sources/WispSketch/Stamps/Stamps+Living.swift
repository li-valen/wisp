import WispVisuals

/// People and other living things.
extension Stamp {
    static let person = Stamp(64, .coral, [
        .shape(Route.band(Route.corners([(26, 66), (25, 92)]), 4.4), .ink, weight: 0.5, isShaded: false),
        .shape(Route.band(Route.corners([(38, 66), (39, 92)]), 4.4), .ink, weight: 0.5, isShaded: false),
        .shape(Route.soft([(15, 90), (29, 90), (29, 97.5), (13, 97.5)], 3.5), .ink, weight: 0.4, isShaded: false),
        .shape(Route.soft([(35, 90), (49, 90), (51, 97.5), (35, 97.5)], 3.5), .ink, weight: 0.4, isShaded: false),
        .shape(Route.round(9.5, 64, 4), .card, weight: 0.8, isShaded: false),
        .shape(Route.round(54.5, 64, 4), .card, weight: 0.8, isShaded: false),
        .shape(Route.band(Route.smooth([(20, 38), (11.5, 48), (9.5, 60)]), 4.8), .accent),
        .shape(Route.band(Route.smooth([(44, 38), (52.5, 48), (54.5, 60)]), 4.8), .accent),
        .shape(Route.soft([(18, 31), (46, 31), (47, 70), (17, 70)], 9), .accent),
        .shape(Route.round(32, 17, 13, 14), .card),
        .spot(Route.loop([(18, 18), (18.5, 7), (30, 1), (42, 4), (46.5, 17), (41, 13), (34, 9), (25, 12)])),
        .spot(Route.round(28, 19, 1.5, 1.8), from: 56),
        .spot(Route.round(37, 19, 1.5, 1.8), from: 56),
        .line(Route.arc(32.5, 22.5, 4, 3, 20, 160), weight: 0.6, from: 80),
    ])

    /// Three of them, close together.
    static let people = Stamp(122, .coral, bust(at: 30, .tint(.lilac)) + bust(at: 92, .tint(.sage)) + bust(at: 61, .accent, top: 14, scale: 1.12))

    private static func bust(at x: Double, _ color: Color, top: Double = 12, scale: Double = 1) -> [Part] {
        func place(_ spots: [Spot]) -> [Spot] { Route.moved(spots, x, top, scale: scale) }
        let body = Route.arc(0, 76, 27, 41, 180, 360) + Route.corners([(27, 76.5), (-27, 76.5)])
        return [
            .shape(place(body), color), .shape(place(Route.round(0, 18, 13.5, 14.5)), .card),
            .spot(place(Route.loop([(-15, 17), (-13, 6), (-2, 1), (11, 5), (15, 17), (9, 13), (1, 9), (-8, 13)]))),
        ]
    }

    static let tree = Stamp(84, .sage, [
        .shape(Route.corners([(37, 60), (47, 60), (48, 84), (53, 97), (31, 97), (36, 84)]), .tint(.apricot)),
        .shape(Route.union([Route.round(42, 26, 23, 23), Route.round(23, 44, 19, 18), Route.round(61, 44, 19, 18), Route.round(42, 53, 25, 15)]), .accent),
        .line(Route.arc(35, 30, 9, 8, 200, 290), weight: 0.65, from: 60),
        .line(Route.arc(56, 47, 9, 8, 10, 100), weight: 0.65, from: 60),
        .line(Route.arc(29, 48, 8, 7, 100, 190), weight: 0.65, from: 60),
    ])

    static let flower = Stamp(64, .coral, [
        .line(Route.smooth([(32, 40), (33, 66), (31, 97)]), weight: 1.2),
        .shape(Route.loop([(32, 78), (42, 64), (56, 62), (50, 75), (38, 81)]), .tint(.sage)),
        .shape(Route.union((0 ..< 6).map { Route.round(32 + 17 * petal($0).x, 27 + 17 * petal($0).y, 10) }), .accent),
        .shape(Route.round(32, 27, 9), .tint(.apricot)),
    ])

    private static func petal(_ index: Int) -> Spot { Spot(1, 0).turned(by: Double(index) * .pi / 3) }

    static let cat = Stamp(92, .apricot, [
        .shape(Route.loop([(62, 88), (78, 90), (86, 76), (80, 60), (72, 62), (77, 72), (72, 80), (60, 78)]), .accent),
        .shape(Route.loop([(38, 46), (22, 66), (18, 90), (38, 97), (60, 95), (68, 78), (58, 54)]), .accent),
        .shape(Route.corners([(14, 34), (13, 5), (28, 15), (45, 15), (59, 4), (60, 33), (52, 47), (37, 52), (22, 47)]), .accent),
        .spot(Route.round(27, 31, 2.2, 3)),
        .spot(Route.round(47, 31, 2.2, 3)),
        .spot(Route.soft([(34, 38), (40, 38), (37, 41.5)], 1)),
        .line(Route.smooth([(31, 45), (34, 45.5), (37, 42), (40, 45.5), (43, 45)]), weight: 0.6, from: 64),
        .line(Route.corners([(16, 38), (2, 35)]), weight: 0.5, from: 80),
        .line(Route.corners([(17, 42), (4, 44)]), weight: 0.5, from: 80),
        .line(Route.corners([(58, 38), (71, 35)]), weight: 0.5, from: 80),
        .line(Route.corners([(57, 42), (69, 44)]), weight: 0.5, from: 80),
        .line(Route.smooth([(36, 97), (37, 88), (36, 80)]), weight: 0.7, from: 50),
    ])

    static let fish = Stamp(150, .lilac, [
        .shape(Route.loop([(108, 50), (128, 28), (145, 18), (138, 48), (146, 82), (127, 74)]), .accent),
        .shape(Route.loop([(60, 22), (72, 4), (92, 8), (94, 26)]), .accent),
        .shape(Route.loop([(6, 52), (30, 26), (66, 16), (100, 32), (120, 50), (100, 70), (66, 86), (30, 76)]), .accent),
        .line(Route.smooth([(42, 27), (52, 50), (42, 75)]), weight: 0.75),
        .spot(Route.round(27, 43, 3.6)),
        .line(Route.arc(70, 50, 7, 9, 290, 430), weight: 0.65, from: 60),
        .line(Route.arc(86, 50, 7, 9, 290, 430), weight: 0.65, from: 60),
    ])

    static let heart = Stamp(108, .coral, [
        .shape(heartRing, .accent),
        .line(Route.arc(30, 32, 13, 14, 190, 280), weight: 0.8, ink: .card, from: 40),
    ])

    private static let heartRing: [Spot] = {
        let left = Outline.smooth(Route.corners([(54, 27), (44, 10), (26, 5), (9, 15), (5, 36), (17, 60), (36, 80), (54, 96)]), isClosed: false)
        return left + Route.mirrored(left, at: 54).reversed().dropFirst().dropLast()
    }()

    static let eye = Stamp(168, .lilac, [
        .line(Route.corners([(36, 26), (28, 11)]), weight: 0.8, from: 30),
        .line(Route.corners([(60, 15), (56, 0)]), weight: 0.8, from: 30),
        .line(Route.corners([(86, 12), (87, -2)]), weight: 0.8, from: 30),
        .line(Route.corners([(112, 16), (118, 2)]), weight: 0.8, from: 30),
        .line(Route.corners([(135, 28), (145, 14)]), weight: 0.8, from: 30),
        .shape(Route.smooth([(6, 54), (40, 25), (84, 13), (128, 25), (162, 54)]) + Route.smooth([(158, 58), (126, 82), (84, 92), (42, 82), (10, 58)]), .card),
        .shape(Route.round(84, 53, 30), .accent),
        .spot(Route.round(84, 53, 14)),
        .spot(Route.round(92, 45, 4.5), .card),
    ])
}
