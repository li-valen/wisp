import WispVisuals

/// Papers and other things on a desk.
extension Stamp {
    static let book = Stamp(140, .coral, [
        .shape(Route.soft([(3, 22), (68, 28), (72, 28), (137, 22), (137, 90), (72, 96), (68, 96), (3, 90)], 4), .accent),
        .shape(sheet, .card),
        .shape(Array(Route.mirrored(sheet, at: 70).reversed()), .card),
    ] + [30.0, 42, 54, 66].flatMap { y -> [Part] in
        let line = Route.smooth([(21, y - 2), (38, y - 2.5), (y > 60 ? 48 : 60, y > 60 ? y - 0.5 : y + 3)])
        return [.line(line, weight: 0.6, from: 50), .line(Route.mirrored(line, at: 70), weight: 0.6, from: 50)]
    })

    private static let sheet = Outline.smooth(Route.corners([(70, 21), (54, 11), (32, 8), (11, 12)]), isClosed: false)
        + Outline.smooth(Route.corners([(11, 80), (32, 76), (54, 79), (70, 89)]), isClosed: false)

    static let page = Stamp(78, .apricot, [
        .shape(Route.corners([(6, 3), (51, 3), (72, 24), (72, 97), (6, 97)]), .card),
        .shape(Route.corners([(51, 3), (51, 24), (72, 24)]), .accent, weight: 0.9, isShaded: false),
        .spot(Route.box(15, 31, 34, 8, 3), .accent),
        .line(Route.corners([(16, 51), (62, 51)]), weight: 0.65),
        .line(Route.corners([(16, 62), (62, 62)]), weight: 0.65),
        .line(Route.corners([(16, 73), (62, 73)]), weight: 0.65),
        .line(Route.corners([(16, 84), (44, 84)]), weight: 0.65),
    ])

    static let folder = Stamp(126, .apricot, [
        .shape(Route.soft([(6, 14), (46, 14), (56, 26), (119, 26), (119, 90), (6, 90)], 5), .accent),
        .shape(Route.box(17, 33, 90, 40, 1), .card, weight: 0.85, isShaded: false),
        .shape(Route.soft([(3, 43), (123, 43), (117, 94), (9, 94)], 5), .accent),
    ])

    static let letter = Stamp(136, .coral, [
        .shape(Route.box(4, 6, 128, 88, 5), .card),
        .line(Route.corners([(7, 91), (46, 53)]), weight: 0.8),
        .line(Route.corners([(129, 91), (90, 53)]), weight: 0.8),
        .spot(Route.soft([(8, 9), (128, 9), (68, 59)], 5), .card),
        .line(Route.smooth([(6, 10), (34, 34), (60, 56), (68, 59), (76, 56), (102, 34), (130, 10)])),
        .shape(Route.round(68, 56, 10), .accent, weight: 0.9),
    ])

    static let bubble = Stamp(130, .sage, [
        .shape(Route.union([Route.box(4, 5, 122, 68, 26), Route.corners([(28, 60), (22, 97), (62, 62)])]), .accent),
        .spot(Route.round(43, 39, 5)), .spot(Route.round(65, 39, 5)), .spot(Route.round(87, 39, 5)),
    ])

    static let pencil = Stamp(100, .apricot, [
        .shape(Route.corners([(4, 96), (12, 69), (31, 88)]), .card),
        .shape(Route.corners([(4, 96), (7, 86), (14, 93)]), .ink, weight: 0.5, isShaded: false),
        .shape(Route.corners([(12, 69), (70, 11), (89, 30), (31, 88)]), .accent),
        .line(Route.corners([(21, 78), (79, 21)]), weight: 0.7),
        .shape(Route.soft([(70, 11), (78, 3), (97, 22), (89, 30)], 5), .tint(.coral)),
    ])

    static let clock = Stamp(100, .coral, [
        .shape(Route.round(50, 50, 46), .accent),
        .shape(Route.round(50, 50, 36), .card, weight: 0.85, isShaded: false),
        .line(Route.corners([(50, 18), (50, 24)])), .line(Route.corners([(50, 76), (50, 82)])),
        .line(Route.corners([(18, 50), (24, 50)])), .line(Route.corners([(76, 50), (82, 50)])),
        .line(Route.corners([(50, 50), (50, 29)]), weight: 1.35),
        .line(Route.corners([(50, 50), (66, 59)]), weight: 1.35),
        .spot(Route.round(50, 50, 3.4)),
    ])

    static let hourglass = Stamp(68, .apricot, [
        .shape(Route.corners([(11, 9), (57, 9)]) + Outline.smooth(Route.corners([(57, 9), (54, 30), (38, 50), (54, 70), (57, 91)]), isClosed: false).dropFirst()
            + Route.corners([(11, 91)]) + Outline.smooth(Route.corners([(11, 91), (14, 70), (30, 50), (14, 30), (11, 9)]), isClosed: false).dropFirst().dropLast(), .card),
        .spot(Route.soft([(18, 30), (50, 30), (35, 48), (33, 48)], 2), .accent),
        .spot(Route.soft([(14, 88), (20, 78), (34, 70), (48, 78), (54, 88)], 3), .accent),
        .line(Route.corners([(34, 50), (34, 72)]), weight: 0.7),
        .shape(Route.box(5, 3, 58, 7, 3), .tint(.lilac), weight: 0.9, isShaded: false),
        .shape(Route.box(5, 90, 58, 7, 3), .tint(.lilac), weight: 0.9, isShaded: false),
    ])

    static let coin = Stamp(100, .apricot, [
        .shape(Route.round(50, 50, 46), .accent),
        .line(Route.arc(50, 50, 36, 36, 0, 360, count: 44), weight: 0.65),
        .line(Route.smooth([(62, 37), (54, 31), (43, 32), (38, 40), (46, 48), (57, 53), (62, 61), (55, 69), (44, 69), (37, 62)]), weight: 1.35),
        .line(Route.corners([(50, 24), (50, 76)]), weight: 1.1),
    ])

    static let lock = Stamp(76, .apricot, [
        .shape(shackle, .card),
        .shape(Route.box(5, 42, 66, 54, 8), .accent),
        .spot(Route.round(38, 63, 6.5)),
        .spot(Route.corners([(35, 65), (41, 65), (43, 82), (33, 82)])),
    ])

    private static let shackle = Route.corners([(14, 46)]) + Route.arc(38, 28, 24, 25, 180, 360) + Route.corners([(62, 46), (51, 46)])
        + Route.arc(38, 28, 13, 14, 360, 180) + Route.corners([(25, 46)])

    static let key = Stamp(52, .apricot, [
        .shape(Route.union([Route.round(26, 24, 21), Route.box(21, 40, 10, 57, 2), Route.box(28, 82, 17, 9, 1.5), Route.box(28, 67, 13, 8, 1.5)]), .accent),
        .shape(Route.round(26, 20, 8), .paper, weight: 0.9, isShaded: false),
    ])

    static let bulb = Stamp(100, .apricot, [
        .line(Route.corners([(50, 9), (50, 0)])),
        .line(Route.corners([(20, 20), (13, 13)])), .line(Route.corners([(80, 20), (87, 13)])),
        .line(Route.corners([(11, 45), (2, 45)])), .line(Route.corners([(89, 45), (98, 45)])),
        .shape(Route.box(38, 74, 24, 21, 5), .card),
        .line(Route.corners([(38, 84), (62, 84)]), weight: 0.75),
        .shape(Route.arc(50, 44, 29, 28, 125, 415, count: 44) + Route.corners([(62, 76), (38, 76)]), .accent),
        .line(Route.smooth([(43, 75), (41, 56), (46, 50), (50, 57), (54, 50), (59, 56), (57, 75)]), weight: 0.75, from: 40),
    ])

    static let lens = Stamp(98, .lilac, [
        .shape(Route.soft([(60, 68), (68, 60), (94, 86), (94, 92), (90, 96), (86, 95)], 4), .tint(.apricot)),
        .shape(Route.round(40, 40, 36), .accent),
        .shape(Route.round(40, 40, 27), .card, weight: 0.85, isShaded: false),
        .line(Route.arc(40, 40, 18, 18, 190, 265), weight: 1),
    ])

    static let box = Stamp(108, .apricot, [
        .shape(Route.corners([(54, 4), (103, 27), (54, 51), (5, 27)]), .card),
        .shape(Route.corners([(5, 27), (54, 51), (54, 97), (5, 72)]), .accent, isShaded: false),
        .shape(Route.corners([(54, 51), (103, 27), (103, 72), (54, 97)]), .accent),
        .shape(Route.corners([(29, 15.5), (78, 39), (78, 54), (72, 57), (72, 42), (23, 18.5)]), .tint(.coral), weight: 0.75, isShaded: false),
    ])

    static let bag = Stamp(84, .sage, [
        .line(Route.arc(42, 30, 17, 25, 180, 360), weight: 1.3),
        .shape(Route.soft([(9, 29), (75, 29), (81, 96), (3, 96)], 5), .accent),
        .spot(Route.round(25, 40, 2.6)), .spot(Route.round(59, 40, 2.6)),
    ])

    /// Two pans that are level.
    static let balance = Stamp(128, .apricot, [
        .line(Route.corners([(64, 10), (64, 92)]), weight: 1.4),
        .line(Route.corners([(20, 22), (108, 22)]), weight: 1.4),
        .shape(Route.round(64, 10, 6), .accent),
        .line(Route.corners([(20, 22), (5, 60)]), weight: 0.7), .line(Route.corners([(20, 22), (35, 60)]), weight: 0.7),
        .line(Route.corners([(108, 22), (93, 60)]), weight: 0.7), .line(Route.corners([(108, 22), (123, 60)]), weight: 0.7),
        .shape(Route.arc(20, 60, 17, 14, 0, 180), .accent),
        .shape(Route.arc(108, 60, 17, 14, 0, 180), .accent),
        .shape(Route.soft([(48, 88), (80, 88), (86, 97), (42, 97)], 3), .accent),
    ])

    static let cup = Stamp(104, .coral, [
        .shape(Route.arc(76, 58, 20, 18, 270, 450) + Route.arc(76, 58, 11, 9, 450, 270), .card),
        .shape(Route.soft([(10, 36), (78, 36), (72, 95), (16, 95)], 8), .accent),
        .line(Route.smooth([(32, 27), (28, 20), (35, 13), (31, 5)]), weight: 0.9),
        .line(Route.smooth([(53, 27), (49, 20), (56, 13), (52, 5)]), weight: 0.9),
    ])
}
