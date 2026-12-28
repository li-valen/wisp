import WispVisuals

/// Buildings, ways to get there, and the land around them.
extension Stamp {
    static let house = Stamp(108, .coral, [
        .shape(Route.box(74, 11, 12, 30), .tint(.apricot)),
        .shape(Route.box(17, 46, 74, 50, 1), .card),
        .shape(Route.soft([(54, 6), (105, 49), (99, 55), (9, 55), (3, 49)], 3), .accent),
        .shape(Route.box(45, 68, 19, 28.5, 1), .tint(.lilac), weight: 0.9, isShaded: false),
        .spot(Route.round(60, 83, 1.7), from: 50),
        .shape(Route.box(24, 66, 13, 13, 1), .tint(.apricot), weight: 0.8, isShaded: false),
        .shape(Route.box(72, 66, 13, 13, 1), .tint(.apricot), weight: 0.8, isShaded: false),
        .line(Route.corners([(30.5, 66), (30.5, 79)]), weight: 0.5, from: 70),
        .line(Route.corners([(78.5, 66), (78.5, 79)]), weight: 0.5, from: 70),
        .line(Route.corners([(8, 96.5), (100, 96.5)]), weight: 0.9),
    ])

    static let building = Stamp(76, .lilac, [
        .shape(Route.box(10, 4, 56, 92, 2), .accent),
    ] + [13.0, 32, 51].flatMap { y in
        [18.0, 33, 48].map { x in .shape(Route.box(x, y, 10, 12, 1), .card, weight: 0.7, isShaded: false) }
    } + [
        .shape(Route.box(29, 74, 18, 22.5, 1), .tint(.apricot), weight: 0.9, isShaded: false),
        .line(Route.corners([(2, 96.5), (74, 96.5)]), weight: 0.9),
    ])

    /// With columns and steps, for a university, a bank, a court or a museum.
    static let hall = Stamp(120, .apricot, [
        .shape(Route.soft([(60, 4), (114, 34), (6, 34)], 2), .accent),
        .shape(Route.round(60, 23, 5), .card, weight: 0.8, isShaded: false, from: 40),
        .shape(Route.box(15, 42, 90, 38), .card, weight: 0, isShaded: false),
    ] + [17.0, 41, 65, 89].map { x in .shape(Route.box(x, 42, 14, 38, 1), .accent, weight: 0.9) } + [
        .shape(Route.box(9, 34, 102, 8.5, 1), .card),
        .shape(Route.box(9, 79.5, 102, 8.5, 1), .card),
        .shape(Route.box(3, 88, 114, 8.5, 1), .card),
    ])

    static let shop = Stamp(112, .coral, [
        .shape(Route.box(11, 34, 90, 62, 1), .card),
        .shape(Route.box(19, 54, 38, 26, 1), .tint(.lilac), weight: 0.85, isShaded: false),
        .line(Route.corners([(26, 74), (38, 60)]), weight: 0.6, ink: .card, from: 50),
        .shape(Route.box(68, 54, 22, 42, 1), .tint(.apricot), weight: 0.85, isShaded: false),
        .spot(Route.round(85, 76, 1.8), from: 50),
    ] + (0 ..< 5).map { index in awning(index) } + [
        .line(Route.corners([(3, 96.5), (109, 96.5)]), weight: 0.9),
    ])

    private static func awning(_ index: Int) -> Part {
        let (left, width) = (6 + Double(index) * 20, 20.0)
        let ring = Route.corners([(left + 2 - Double(index), 8), (left + width + 1 - Double(index), 8), (left + width, 34)]) + Route.arc(left + width / 2, 34, width / 2, 11, 0, 180, count: 12)
        return .shape(ring, index.isMultiple(of: 2) ? .accent : .card, weight: 0.9, isShaded: false)
    }

    static let factory = Stamp(136, .lilac, [
        .shape(Route.soft([(18, 92), (21, 22), (35, 22), (38, 92)], 1), .tint(.apricot)),
        .shape(Route.union([Route.round(33, 13, 6), Route.round(42, 9, 7.5), Route.round(54, 11, 8), Route.round(65, 9, 6)]), .card, weight: 0.85, isShaded: false),
        .shape(Route.corners([(8, 96), (8, 58), (47, 58), (47, 38), (75, 58), (75, 38), (103, 58), (103, 38), (130, 58), (130, 96)]), .accent),
        .shape(Route.box(20, 69, 15, 13, 1), .card, weight: 0.8, isShaded: false),
        .shape(Route.box(45, 69, 15, 13, 1), .card, weight: 0.8, isShaded: false),
        .shape(Route.box(70, 69, 15, 13, 1), .card, weight: 0.8, isShaded: false),
        .shape(Route.box(97, 70, 18, 26.5, 1), .card, weight: 0.8, isShaded: false),
        .line(Route.corners([(2, 96.5), (134, 96.5)]), weight: 0.9),
    ])

    static let mountain = Stamp(166, .lilac, [
        .shape(Route.soft([(112, 26), (163, 95), (62, 95)], 3), .accent),
        .shape(Route.soft([(62, 5), (122, 95), (3, 95)], 3), .accent),
        .shape(Route.corners([(62, 6.5), (81, 34), (71, 30), (63, 40), (54, 31), (43, 35)]), .card, weight: 0.9, isShaded: false),
    ])

    static let car = Stamp(170, .coral, [
        .shape(Route.soft([(5, 76), (5, 48), (34, 40), (54, 12), (106, 12), (130, 40), (162, 48), (165, 76)], 9), .accent),
        .shape(Route.soft([(45, 39), (60, 20), (78, 20), (78, 39)], 3), .card, weight: 0.85, isShaded: false),
        .shape(Route.soft([(85, 20), (102, 20), (118, 39), (85, 39)], 3), .card, weight: 0.85, isShaded: false),
        .line(Route.corners([(82, 42), (82, 72)]), weight: 0.6, from: 40),
        .line(Route.corners([(90, 50), (99, 50)]), weight: 0.9, from: 40),
        .shape(Route.round(40, 77, 17), .card),
        .shape(Route.round(40, 77, 7), .ink, weight: 0, isShaded: false),
        .shape(Route.round(130, 77, 17), .card),
        .shape(Route.round(130, 77, 7), .ink, weight: 0, isShaded: false),
        .shape(Route.round(158, 56, 3.6), .tint(.apricot), weight: 0.7, isShaded: false),
    ])

    static let rocket = Stamp(68, .coral, [
        .shape(Route.loop([(26, 80), (34, 99), (42, 80), (34, 76)]), .tint(.apricot)),
        .shape(Route.soft([(18, 50), (3, 70), (4, 86), (20, 76)], 3), .accent),
        .shape(Route.soft([(50, 50), (65, 70), (64, 86), (48, 76)], 3), .accent),
        .shape(Outline.smooth(Route.corners([(34, 1), (47, 17), (52, 42), (47, 80)]), isClosed: false) + Outline.smooth(Route.corners([(21, 80), (16, 42), (21, 17), (34, 1)]), isClosed: false).dropLast(), .card),
        .shape(Route.round(34, 37, 8.5), .tint(.lilac), weight: 0.9),
        .line(Route.corners([(21, 70), (47, 70)]), weight: 0.8),
    ])

    static let flag = Stamp(80, .coral, [
        .shape(Outline.smooth(Route.corners([(13, 9), (32, 5), (52, 13), (74, 9)]), isClosed: false) + Outline.smooth(Route.corners([(74, 50), (52, 54), (32, 46), (13, 50)]), isClosed: false), .accent),
        .line(Route.corners([(12, 3), (13, 98)]), weight: 1.4),
    ])

    static let door = Stamp(62, .apricot, [
        .shape(Route.box(5, 3, 52, 93, 1), .card),
        .shape(Route.box(11, 9, 40, 87.5, 1), .accent),
        .shape(Route.box(18, 17, 26, 27, 1), .accent, weight: 0.7, isShaded: false, from: 40),
        .shape(Route.box(18, 59, 26, 27, 1), .accent, weight: 0.7, isShaded: false, from: 40),
        .spot(Route.round(45, 52, 2.6)),
        .line(Route.corners([(1, 96.5), (61, 96.5)]), weight: 0.9),
    ])
}
