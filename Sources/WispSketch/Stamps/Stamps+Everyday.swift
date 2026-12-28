import WispVisuals

/// What questions about the body, about nature and about getting somewhere are full of.
extension Stamp {
    static let leaf = Stamp(98, .sage, [
        .shape(Route.smooth([(17, 86), (10, 60), (24, 32), (54, 14), (92, 5)]) + Route.smooth([(92, 5), (90, 36), (74, 66), (46, 84), (17, 86)]).dropFirst().dropLast(), .accent),
        .line(Route.smooth([(4, 97), (20, 82), (48, 51), (76, 21)]), weight: 1.1),
        .line(Route.smooth([(34, 66), (32, 52), (35, 41)]), weight: 0.65, from: 50),
        .line(Route.smooth([(50, 49), (50, 36), (55, 26)]), weight: 0.65, from: 50),
        .line(Route.smooth([(38, 62), (52, 64), (62, 60)]), weight: 0.65, from: 50),
        .line(Route.smooth([(54, 45), (67, 46), (77, 41)]), weight: 0.65, from: 50),
    ])

    static let drop = Stamp(68, .lilac, [
        .shape(Array(Route.smooth([(34, 3), (46, 27), (60, 51), (62, 72), (50, 91), (34, 97), (18, 91), (6, 72), (8, 51), (22, 27), (34, 3)]).dropLast()), .accent),
        .line(Route.arc(35, 66, 17, 19, 110, 185), weight: 0.9, ink: .card, from: 40),
    ])

    static let brain = Stamp(122, .coral, [
        .shape(Route.band(Route.smooth([(76, 70), (72, 84), (74, 95)]), 6), .tint(.apricot)),
        .shape(Route.round(92, 73, 18, 13), .tint(.lilac)),
        .shape(Route.union([
            Route.round(28, 48, 22, 20), Route.round(40, 28, 22, 20), Route.round(66, 22, 24, 18), Route.round(92, 33, 22, 20), Route.round(101, 53, 17, 16),
            Route.round(62, 50, 34, 26), Route.round(42, 65, 20, 13),
        ]), .accent),
        .line(Route.smooth([(18, 42), (28, 38), (34, 46), (30, 56)]), weight: 0.75, from: 36),
        .line(Route.smooth([(38, 20), (46, 28), (42, 38), (50, 44)]), weight: 0.75, from: 36),
        .line(Route.smooth([(62, 14), (60, 26), (70, 32), (66, 42)]), weight: 0.75, from: 36),
        .line(Route.smooth([(84, 22), (82, 34), (92, 40), (88, 50)]), weight: 0.75, from: 36),
        .line(Route.smooth([(44, 58), (56, 54), (66, 60), (80, 56), (90, 60)]), weight: 0.75, from: 36),
    ])

    static let fire = Stamp(78, .coral, [
        .shape(Array(Route.smooth([(42, 2), (47, 20), (64, 38), (72, 62), (62, 86), (39, 97), (15, 87), (6, 64), (12, 42), (22, 30), (27, 44), (36, 26), (42, 2)]).dropLast()), .accent),
        .shape(Array(Route.smooth([(41, 45), (48, 59), (56, 72), (50, 88), (39, 93), (27, 87), (23, 73), (32, 62), (41, 45)]).dropLast()), .tint(.apricot), weight: 0.85),
    ])

    static let hand = Stamp(88, .apricot, [
        .shape(Route.union([
            Route.soft([(20, 46), (72, 48), (71, 76), (60, 97), (34, 97), (20, 78)], 12),
            Route.band(Route.corners([(27, 56), (21, 17)]), 7), Route.band(Route.corners([(41, 54), (39, 9)]), 7.2),
            Route.band(Route.corners([(55, 54), (58, 12)]), 7), Route.band(Route.corners([(66, 60), (76, 25)]), 6.4), Route.band(Route.smooth([(28, 80), (14, 68), (9, 52)]), 7),
        ]), .accent),
        .line(Route.smooth([(34, 66), (44, 71), (58, 68)]), weight: 0.65, from: 46),
        .line(Route.smooth([(31, 78), (38, 85), (39, 92)]), weight: 0.65, from: 46),
    ])

    static let ear = Stamp(72, .apricot, [
        .shape(Route.loop([(38, 4), (59, 13), (67, 34), (59, 53), (49, 66), (45, 86), (32, 97), (18, 90), (15, 72), (7, 52), (6, 28), (18, 10)]), .accent),
        .line(Route.smooth([(17, 44), (17, 27), (33, 16), (50, 23), (54, 38), (45, 50)]), weight: 0.85),
        .line(Route.smooth([(28, 41), (39, 34), (42, 44), (31, 54), (31, 65), (38, 70)]), weight: 0.85, from: 30),
    ])

    static let lungs = Stamp(124, .coral, [
        .shape(Route.band(Route.corners([(62, 5), (62, 42)]), 6), .card),
        .shape(lung, .accent), .shape(Array(Route.mirrored(lung, at: 62).reversed()), .accent),
        .line(Route.smooth([(62, 38), (52, 50), (38, 60), (28, 76)]), weight: 0.9), .line(Route.smooth([(62, 38), (72, 50), (86, 60), (96, 76)]), weight: 0.9),
        .line(Route.smooth([(44, 56), (45, 68), (42, 78)]), weight: 0.65, from: 40), .line(Route.smooth([(80, 56), (79, 68), (82, 78)]), weight: 0.65, from: 40),
        .line(Route.smooth([(56, 16), (68, 16)]), weight: 0.6, from: 50), .line(Route.smooth([(56, 25), (68, 25)]), weight: 0.6, from: 50),
    ])

    private static let lung = Route.loop([(53, 40), (44, 23), (28, 27), (13, 50), (5, 78), (10, 94), (28, 93), (48, 86), (55, 70)])

    static let boat = Stamp(116, .coral, [
        .line(Route.corners([(57, 72), (57, 3)]), weight: 1.2),
        .shape(Route.smooth([(62, 7), (84, 30), (101, 62)]) + Route.corners([(62, 62)]), .card),
        .shape(Route.smooth([(52, 17), (34, 38), (20, 62)]) + Route.corners([(52, 62)]), .tint(.apricot)),
        .shape(Route.soft([(8, 70), (109, 70), (93, 92), (26, 92)], 6), .accent),
        .line(Route.smooth([(3, 95), (16, 92), (30, 97), (46, 93), (62, 97), (78, 93), (94, 97), (112, 93)]), weight: 0.8),
    ])

    static let plane = Stamp(132, .lilac, [
        .shape(Route.soft([(64, 42), (86, 42), (62, 8), (50, 8)], 4), .accent),
        .shape(Route.soft([(12, 48), (3, 18), (17, 18), (36, 44)], 4), .accent),
        .shape(Route.loop([(6, 52), (20, 42), (60, 37), (102, 38), (120, 45), (128, 54), (116, 62), (80, 66), (34, 63), (12, 59)]), .card),
        .shape(Route.soft([(54, 55), (86, 55), (56, 92), (42, 92)], 4), .accent),
        .spot(Route.box(104, 43, 13, 7, 3)),
        .spot(Route.round(46, 48, 2.6), from: 40), .spot(Route.round(58, 47, 2.6), from: 40), .spot(Route.round(70, 46.5, 2.6), from: 40), .spot(Route.round(82, 46.5, 2.6), from: 40),
    ])

    static let train = Stamp(134, .sage, [
        .line(Route.corners([(2, 96), (132, 96)]), weight: 1),
        .shape(Route.round(28, 84, 11), .card), .shape(Route.round(58, 84, 11), .card), .shape(Route.round(98, 84, 11), .card),
        .shape(Route.soft([(5, 5), (88, 5), (116, 36), (129, 58), (129, 80), (5, 80)], 9), .accent),
        .shape(Route.box(15, 16, 22, 22, 4), .card, weight: 0.85, isShaded: false), .shape(Route.box(45, 16, 22, 22, 4), .card, weight: 0.85, isShaded: false),
        .shape(Route.soft([(76, 16), (85, 16), (104, 38), (76, 38)], 4), .card, weight: 0.85, isShaded: false),
        .spot(Route.box(5, 52, 118, 6), .card),
        .spot(Route.round(119, 67, 4), .tint(.apricot)),
    ])

    static let bird = Stamp(124, .lilac, [
        .line(Route.corners([(58, 76), (56, 95), (48, 97)]), weight: 0.9), .line(Route.corners([(70, 75), (71, 95), (63, 97)]), weight: 0.9),
        .shape(Route.soft([(88, 46), (121, 28), (120, 54), (92, 66)], 5), .accent),
        .shape(Route.corners([(20, 19), (2, 27), (20, 33)]), .tint(.apricot)),
        .shape(Route.union([Route.round(35, 23, 19), Route.loop([(18, 28), (34, 16), (56, 30), (84, 42), (100, 54), (86, 72), (58, 80), (32, 70), (20, 50)])]), .accent),
        .shape(Route.loop([(48, 45), (68, 41), (90, 54), (84, 63), (64, 65), (50, 57)]), .card, weight: 0.9),
        .spot(Route.round(30, 21, 2.8)),
    ])

    static let apple = Stamp(92, .coral, [
        .shape(Route.loop([(46, 32), (62, 25), (80, 31), (88, 51), (82, 76), (66, 95), (46, 91), (26, 95), (10, 76), (4, 51), (12, 31), (30, 25)]), .accent),
        .line(Route.smooth([(46, 35), (46, 20), (52, 5)]), weight: 1.3),
        .shape(Route.smooth([(50, 19), (58, 6), (79, 4)]) + Route.smooth([(79, 4), (72, 18), (50, 19)]).dropFirst().dropLast(), .tint(.sage)),
        .line(Route.arc(28, 53, 12, 14, 180, 265), weight: 0.9, ink: .card, from: 40),
    ])

    static let microphone = Stamp(66, .lilac, [
        .shape(Route.box(18, 3, 30, 54, 15), .accent),
        .line(Route.arc(33, 40, 26, 27, 0, 180), weight: 1.1), .line(Route.corners([(33, 67), (33, 90)]), weight: 1.1),
        .shape(Route.box(15, 89, 36, 8, 4), .card, weight: 0.9, isShaded: false),
        .line(Route.corners([(26, 18), (40, 18)]), weight: 0.65, from: 36), .line(Route.corners([(26, 27), (40, 27)]), weight: 0.65, from: 36),
        .line(Route.corners([(26, 36), (40, 36)]), weight: 0.65, from: 36),
    ])

    static let bridge = Stamp(164, .coral, [
        .line(Route.smooth([(3, 60), (24, 42), (44, 9)]), weight: 0.9), .line(Route.smooth([(161, 60), (140, 42), (120, 9)]), weight: 0.9),
        .line(Route.smooth([(44, 9), (60, 40), (82, 52), (104, 40), (120, 9)]), weight: 0.9),
    ] + [(16.0, 49.0), (30, 34), (58, 37), (70, 48), (82, 52), (94, 48), (106, 37), (134, 34), (148, 49)].map { x, y in
        .line(Route.corners([(x, y), (x, 66)]), weight: 0.6, from: 40)
    } + [
        .shape(Route.box(38, 4, 12, 88, 2), .accent), .shape(Route.box(114, 4, 12, 88, 2), .accent),
        .shape(Route.box(2, 64, 160, 10, 3), .tint(.apricot)),
        .line(Route.smooth([(6, 92), (22, 96), (40, 92), (60, 97), (82, 92), (104, 97), (124, 92), (142, 96), (158, 92)]), weight: 0.8),
    ])
}
