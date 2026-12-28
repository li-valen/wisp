import WispVisuals

/// Computers and what they are connected with.
extension Stamp {
    static let computer = Stamp(124, .lilac, [
        .shape(Route.box(17, 6, 90, 66, 7), .card),
        .shape(Route.box(24, 13, 76, 51, 3), .accent, weight: 0.8, isShaded: false),
        .line(Route.corners([(33, 25), (39, 30), (33, 35)]), weight: 0.85, from: 36),
        .line(Route.corners([(45, 35), (62, 35)]), weight: 0.85, from: 36),
        .line(Route.corners([(33, 47), (76, 47)]), weight: 0.6, from: 80),
        .shape(Route.soft([(13, 72), (111, 72), (121, 90), (117, 95), (7, 95), (3, 90)], 4), .card),
        .line(Route.corners([(27, 79), (97, 79)]), weight: 0.6, from: 50),
        .line(Route.corners([(50, 88), (74, 88)]), weight: 0.8, from: 50),
    ])

    static let phone = Stamp(56, .lilac, [
        .shape(Route.box(4, 3, 48, 94, 9), .card),
        .shape(Route.box(9, 13, 38, 70, 3), .accent, weight: 0.8, isShaded: false),
        .line(Route.corners([(23, 8), (33, 8)]), weight: 0.7, from: 50),
        .line(Route.corners([(21, 90), (35, 90)]), weight: 1),
        .shape(Route.box(14, 20, 22, 11, 5), .card, weight: 0.6, isShaded: false, from: 46),
        .shape(Route.box(20, 37, 22, 11, 5), .card, weight: 0.6, isShaded: false, from: 46),
        .shape(Route.box(14, 54, 18, 11, 5), .card, weight: 0.6, isShaded: false, from: 46),
    ])

    static let server = Stamp(80, .sage, [
        .line(Route.corners([(17, 94), (17, 99)]), weight: 1.6),
        .line(Route.corners([(63, 94), (63, 99)]), weight: 1.6),
        .shape(Route.box(5, 3, 70, 92, 6), .card),
        .shape(Route.box(12, 10, 56, 22, 3), .accent, weight: 0.85, isShaded: false),
        .shape(Route.box(12, 38, 56, 22, 3), .accent, weight: 0.85, isShaded: false),
        .shape(Route.box(12, 66, 56, 22, 3), .accent, weight: 0.85, isShaded: false),
    ] + [21.0, 49, 77].flatMap { y -> [Part] in
        [.spot(Route.round(21, y, 3)), .spot(Route.round(30, y, 3), .card, from: 40), .line(Route.corners([(42, y), (60, y)]), weight: 0.8, from: 36)]
    })

    static let database = Stamp(80, .apricot, [
        .shape(Route.arc(40, 18, 34, 14, 180, 0) + Route.arc(40, 82, 34, 14, 0, 180), .accent),
        .line(Route.arc(40, 40, 34, 14, 180, 0)),
        .line(Route.arc(40, 61, 34, 14, 180, 0)),
        .shape(Route.round(40, 18, 34, 14), .card, isShaded: false),
    ])

    static let cloud = Stamp(150, .lilac, [
        .shape(Route.union([
            Route.round(38, 62, 32, 30), Route.round(70, 38, 34, 33), Route.round(108, 56, 36, 35), Route.box(20, 60, 106, 32, 14),
        ]), .accent),
        .line(Route.arc(62, 40, 17, 16, 190, 280), weight: 0.7, from: 50),
        .line(Route.arc(110, 56, 20, 19, 290, 370), weight: 0.7, from: 50),
    ])

    static let globe = Stamp(100, .sage, [
        .shape(Route.round(50, 50, 46), .accent),
        .line(Route.arc(50, 50, 19, 46, 0, 360, count: 48), weight: 0.75),
        .line(Route.corners([(4, 50), (96, 50)]), weight: 0.75),
        .line(Route.smooth([(11, 26), (30, 31), (50, 33), (70, 31), (89, 26)]), weight: 0.75, from: 40),
        .line(Route.smooth([(11, 74), (30, 69), (50, 67), (70, 69), (89, 74)]), weight: 0.75, from: 40),
    ])

    static let robot = Stamp(88, .lilac, [
        .line(Route.corners([(44, 20), (44, 9)])),
        .shape(Route.round(44, 6, 4.5), .tint(.coral), weight: 0.8, isShaded: false),
        .line(Route.corners([(30, 88), (30, 97), (22, 97)]), weight: 1.1),
        .line(Route.corners([(58, 88), (58, 97), (66, 97)]), weight: 1.1),
        .line(Route.smooth([(20, 66), (9, 72), (8, 84)]), weight: 1.1),
        .line(Route.smooth([(68, 66), (79, 72), (80, 84)]), weight: 1.1),
        .shape(Route.box(20, 58, 48, 31, 6), .accent),
        .shape(Route.box(10, 18, 68, 38, 11), .accent),
        .shape(Route.box(18, 26, 52, 22, 8), .card, weight: 0.8, isShaded: false),
        .spot(Route.round(33, 36, 3.6, 4.2)),
        .spot(Route.round(55, 36, 3.6, 4.2)),
        .line(Route.arc(44, 39, 5, 3.6, 20, 160), weight: 0.7, from: 60),
        .shape(Route.round(44, 73, 5), .tint(.apricot), weight: 0.7, isShaded: false, from: 46),
    ])

    static let chip = Stamp(100, .sage, [22.0, 41, 60, 79].flatMap { place -> [Part] in
        [
            .line(Route.corners([(place - 0.5, 14), (place - 0.5, 2)]), weight: 1.2), .line(Route.corners([(place - 0.5, 86), (place - 0.5, 98)]), weight: 1.2),
            .line(Route.corners([(14, place - 0.5), (2, place - 0.5)]), weight: 1.2), .line(Route.corners([(86, place - 0.5), (98, place - 0.5)]), weight: 1.2),
        ]
    } + [
        .shape(Route.box(12, 12, 76, 76, 6), .accent),
        .shape(Route.box(29, 29, 42, 42, 3), .card, weight: 0.8, isShaded: false),
        .spot(Route.round(21, 21, 2.8)),
        .line(Route.corners([(38, 43), (62, 43)]), weight: 0.7, from: 60),
        .line(Route.corners([(38, 50), (62, 50)]), weight: 0.7, from: 60),
        .line(Route.corners([(38, 57), (53, 57)]), weight: 0.7, from: 60),
    ])

    static let gear = Stamp(100, .lilac, [
        .shape(cog, .accent),
        .shape(Route.round(50, 50, 15), .paper, isShaded: false),
    ])

    private static let cog = Route.soft((0 ..< 8).flatMap { tooth -> [Route.Pair] in
        [(-0.29, 34.0), (-0.19, 47), (0.19, 47), (0.29, 34)].map { offset, reach in
            let way = Spot(0, -1).turned(by: Double(tooth) * .pi / 4 + offset) * reach
            return (50 + way.x, 50 + way.y)
        }
    }, 3)

    static let camera = Stamp(126, .apricot, [
        .shape(Route.soft([(38, 24), (46, 8), (78, 8), (86, 24)], 4), .accent),
        .shape(Route.box(5, 22, 116, 72, 9), .accent),
        .shape(Route.round(62, 58, 27), .card),
        .shape(Route.round(62, 58, 16), .tint(.lilac), weight: 0.85),
        .line(Route.arc(62, 58, 9, 9, 190, 270), weight: 0.8, ink: .card, from: 40),
        .spot(Route.round(106, 37, 4)),
    ])
}
