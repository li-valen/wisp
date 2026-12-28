import Foundation
import WispVisuals

/// From biology, chemistry and physics.
extension Stamp {
    static let cell = Stamp(126, .sage, [
        .shape(Route.loop([(6, 52), (15, 22), (44, 6), (80, 5), (110, 22), (121, 54), (108, 84), (74, 96), (38, 94), (13, 78)]), .accent),
        .line(Route.loop([(12, 52), (20, 27), (46, 12), (79, 11), (105, 26), (115, 54), (103, 80), (73, 90), (40, 88), (18, 75)]) + Route.corners([(12, 52)]),
              weight: 0.5, from: 70),
        .shape(Route.loop([(48, 46), (56, 31), (74, 28), (88, 40), (86, 58), (70, 67), (54, 62)]), .tint(.lilac)),
        .spot(Route.round(73, 46, 6.5, 6)),
        .shape(bean(at: (32, 72), tilt: -28), .tint(.apricot), weight: 0.8),
        .line(Route.turned(Route.corners([(24, 72), (27.5, 68.5), (31, 75), (34.5, 69), (39, 73)]), 28 - 56, around: (32, 72)), weight: 0.5, from: 80),
        .shape(bean(at: (96, 74), tilt: 24), .tint(.apricot), weight: 0.8),
        .line(Route.turned(Route.corners([(88, 74), (91.5, 70.5), (95, 77), (98.5, 71), (103, 75)]), 24, around: (96, 74)), weight: 0.5, from: 80),
        .shape(Route.round(31, 38, 8, 7.4), .card, weight: 0.8, from: 40),
        .spot(Route.round(100, 34, 2), from: 40),
        .spot(Route.round(106, 47, 2), from: 40),
        .spot(Route.round(60, 81, 2), from: 40),
        .spot(Route.round(70, 78, 2), from: 40),
        .spot(Route.round(47, 23, 2), from: 40),
    ])

    private static func bean(at middle: (Double, Double), tilt: Double) -> [Spot] {
        Route.turned(Route.soft([(middle.0 - 13, middle.1 - 7.5), (middle.0 + 13, middle.1 - 7.5), (middle.0 + 13, middle.1 + 7.5), (middle.0 - 13, middle.1 + 7.5)], 7.4), tilt, around: middle)
    }

    static let neuron = Stamp(196, .lilac, [
        .line(Route.smooth([(66, 50), (110, 53), (150, 48), (166, 50)]), weight: 1.5),
        .line(Route.smooth([(164, 50), (174, 40), (186, 30)]), weight: 1.2),
        .line(Route.smooth([(164, 50), (176, 51), (189, 52)]), weight: 1.2),
        .line(Route.smooth([(164, 50), (173, 61), (185, 72)]), weight: 1.2),
        .shape(Route.round(187, 28, 5), .tint(.coral), weight: 0.8),
        .shape(Route.round(190, 52, 5), .tint(.coral), weight: 0.8),
        .shape(Route.round(187, 74, 5), .tint(.coral), weight: 0.8),
        .shape(Route.box(74, 43, 24, 17, 8), .tint(.apricot), weight: 0.9),
        .shape(Route.box(104, 43, 24, 17, 8), .tint(.apricot), weight: 0.9),
        .shape(Route.box(134, 40, 24, 17, 8), .tint(.apricot), weight: 0.9),
        .shape(soma, .accent),
        .shape(Route.round(38, 50, 10), .card, weight: 0.8),
        .spot(Route.round(38, 50, 3.5)),
    ])

    /// The body with its short branches, in one line.
    private static let soma = Outline.smooth(Route.corners([
        (68, 50), (57, 44), (56, 32), (64, 16), (58, 12), (49, 26), (42, 28), (38, 20), (39, 3), (32, 3), (30, 20), (25, 28), (10, 18), (6, 23), (20, 38), (20, 46),
        (3, 50), (3, 56), (19, 56), (22, 66), (9, 82), (14, 86), (30, 73), (36, 75), (38, 96), (45, 95), (45, 74), (54, 68), (66, 80), (70, 75), (58, 59),
    ]), isClosed: true)

    static let dna = Stamp(56, .coral, [
        .line(Route.corners([(11, 12), (45, 12)]), weight: 0.9, from: 30),
        .line(Route.corners([(17, 21), (39, 21)]), weight: 0.9, from: 30),
        .line(Route.corners([(17, 39), (39, 39)]), weight: 0.9, from: 30),
        .line(Route.corners([(9, 50), (47, 50)]), weight: 0.9, from: 30),
        .line(Route.corners([(17, 61), (39, 61)]), weight: 0.9, from: 30),
        .line(Route.corners([(17, 79), (39, 79)]), weight: 0.9, from: 30),
        .line(Route.corners([(11, 88), (45, 88)]), weight: 0.9, from: 30),
        .shape(ribbon(phase: 0), .tint(.lilac), weight: 0.85, isShaded: false),
        .shape(ribbon(phase: .pi), .accent, weight: 0.85, isShaded: false),
    ])

    /// One strand, three half turns from top to bottom.
    private static func ribbon(phase: Double) -> [Spot] {
        func edge(_ offset: Double) -> [Spot] {
            (0 ... 40).map { step -> Spot in
                let part = Double(step) / 40, turn = part * 2.5 * Double.pi + phase + Double.pi / 4
                return Spot(28 + 20 * sin(turn) + offset, 3 + 94 * part)
            }
        }
        return edge(-3.6) + edge(3.6).reversed()
    }

    static let virus = Stamp(104, .coral, (0 ..< 10).flatMap { index -> [Part] in
        let way = Spot(1, 0).turned(by: Double(index) / 10 * 2 * .pi + 0.3), middle = Spot(52, 50)
        let tip = middle + way * 42
        return [.line([middle + way * 26, tip]), .shape(Route.round(tip.x, tip.y, 5), .tint(.apricot), weight: 0.85, isShaded: false)]
    } + [
        .shape(Route.round(52, 50, 29), .accent),
        .spot(Route.round(43, 41, 4.4), .card),
        .spot(Route.round(61, 45, 3.4), .card),
        .spot(Route.round(49, 59, 3.8), .card),
        .spot(Route.round(65, 60, 2.8), .card),
    ])

    static let microbe = Stamp(170, .sage, [
        .line(Route.smooth([(116, 50), (128, 40), (138, 54), (148, 42), (164, 50)]), weight: 0.9),
        .line(Route.smooth([(112, 66), (125, 62), (134, 76), (146, 68), (158, 78)]), weight: 0.9),
        .shape(Route.box(5, 18, 116, 64, 32), .accent),
        .line(Route.smooth([(38, 52), (46, 38), (58, 40), (56, 56), (68, 62), (78, 48), (90, 46)]), weight: 0.9),
        .spot(Route.round(30, 38, 2.6)), .spot(Route.round(72, 32, 2.6)), .spot(Route.round(94, 66, 2.6)), .spot(Route.round(34, 66, 2.6)),
        .line(Route.corners([(30, 18), (26, 6)]), weight: 0.7), .line(Route.corners([(60, 17), (60, 4)]), weight: 0.7), .line(Route.corners([(90, 18), (95, 6)]), weight: 0.7),
        .line(Route.corners([(30, 83), (26, 95)]), weight: 0.7), .line(Route.corners([(60, 83), (60, 96)]), weight: 0.7), .line(Route.corners([(90, 83), (95, 95)]), weight: 0.7),
    ])

    static let atom = Stamp(110, .coral, [0, 60, 120].map { tilt in
        .line(Route.turned(Route.arc(55, 50, 50, 17, 0, 360, count: 60), Double(tilt), around: (55, 50)), weight: 0.85)
    } + [
        .shape(Route.round(50, 46, 8), .accent, weight: 0.8),
        .shape(Route.round(61, 48, 8), .tint(.lilac), weight: 0.8),
        .shape(Route.round(54, 56, 8), .accent, weight: 0.8),
        .shape(Route.round(104, 50, 4.5), .tint(.sage), weight: 0.7),
        .shape(Route.round(31.5, 8.5, 4.5), .tint(.sage), weight: 0.7),
        .shape(Route.round(31.5, 91.5, 4.5), .tint(.sage), weight: 0.7),
    ])

    static let flask = Stamp(84, .coral, [
        .shape(Route.soft([(31, 6), (53, 6), (53, 36), (79, 88), (74, 96), (10, 96), (5, 88), (31, 36)], 5), .card),
        .spot(Route.soft([(20, 61), (64, 61), (76, 87), (71, 94), (13, 94), (8, 87)], 5), .accent),
        .line(Route.smooth([(19, 62), (31, 59), (42, 62), (53, 65), (65, 61)]), weight: 0.75),
        .line(Route.corners([(26, 6), (58, 6)]), weight: 1.3),
        .shape(Route.round(34, 78, 5), .card, weight: 0.7),
        .shape(Route.round(50, 72, 3.4), .card, weight: 0.7),
        .shape(Route.round(54, 84, 4), .card, weight: 0.7),
    ])

    static let magnet = Stamp(88, .coral, [
        .shape(horseshoe, .accent),
        .shape(Route.box(6, 76, 24, 20, 1), .card),
        .shape(Route.box(58, 76, 24, 20, 1), .card),
    ])

    private static let horseshoe = Route.corners([(6, 96)]) + Route.arc(44, 43, 38, 38, 180, 360) + Route.corners([(82, 96), (58, 96)])
        + Route.arc(44, 43, 14, 15, 360, 180) + Route.corners([(30, 96)])

    static let battery = Stamp(60, .sage, [
        .shape(Route.box(20, 3, 20, 14, 3), .card),
        .shape(Route.box(5, 12, 50, 85, 8), .card),
        .spot(Route.box(10, 44, 40, 48, 4), .accent),
        .line(Route.corners([(10, 44), (50, 44)]), weight: 0.7),
        .line(Route.corners([(30, 21), (30, 35)]), weight: 1.1),
        .line(Route.corners([(23, 28), (37, 28)]), weight: 1.1),
        .line(Route.corners([(23, 78), (37, 78)]), weight: 1.1),
    ])

    static let spring = Stamp(48, .lilac, [
        .line(Route.corners([(4, 3), (44, 3)]), weight: 1.4),
        .line(Route.corners([(4, 97), (44, 97)]), weight: 1.4),
        .line(coil, weight: 1.2),
    ])

    private static let coil: [Spot] = {
        let turns = (0 ... 150).map { step -> Spot in
            let part = Double(step) / 150, turn = part * 11 * Double.pi
            return Spot(24 - 19 * cos(turn), 14 + 72 * part + 5 * sin(turn))
        }
        return Route.corners([(24, 3), (5, 6)]) + turns + Route.corners([(43, 94), (24, 97)])
    }()

    static let weight = Stamp(92, .lilac, [
        .shape(Route.round(46, 17, 13), .card),
        .shape(Route.round(46, 17, 6), .paper, weight: 0.85, isShaded: false),
        .shape(Route.soft([(22, 28), (70, 28), (88, 96), (4, 96)], 6), .accent),
        .line(Route.corners([(30, 78), (62, 78)]), weight: 0.8, from: 50),
    ])

    static let ball = Stamp(100, .coral, [
        .shape(Route.round(50, 50, 46), .accent),
        .line(Route.arc(50, 50, 33, 33, 195, 255), weight: 1.3, ink: .card),
    ])

    static let sun = Stamp(100, .apricot, (0 ..< 12).map { index in
        let way = Spot(1, 0).turned(by: Double(index) * .pi / 6), middle = Spot(50, 50)
        return .line([middle + way * 32, middle + way * (index.isMultiple(of: 2) ? 48 : 42)], weight: 1.1)
    } + [.shape(Route.round(50, 50, 24), .accent)])

    static let moon = Stamp(72, .apricot, [
        .shape(Route.arc(50, 50, 46, 46, 72, 292, count: 44) + Outline.smooth(Route.corners([(67.2, 7.3), (45, 30), (42, 56), (64.2, 93.7)]), isClosed: false).dropFirst().dropLast(), .accent),
    ])

    static let star = Stamp(104, .apricot, [
        .shape(Route.soft((0 ..< 10).map { index in
            let way = Spot(0, -1).turned(by: Double(index) * .pi / 5) * (index.isMultiple(of: 2) ? 52 : 23)
            return (52 + way.x, 54 + way.y)
        }, 4), .accent),
    ])

    static let earth = Stamp(100, .lilac, [
        .shape(Route.round(50, 50, 46), .accent),
        .shape(Route.loop([(22, 20), (40, 12), (52, 20), (47, 32), (36, 36), (33, 48), (22, 44), (15, 32)]), .tint(.sage), weight: 0.75, isShaded: false),
        .shape(Route.loop([(38, 56), (52, 58), (57, 68), (48, 82), (42, 90), (37, 74)]), .tint(.sage), weight: 0.75, isShaded: false),
        .shape(Route.loop([(66, 24), (80, 22), (89, 38), (91, 52), (78, 60), (70, 48), (64, 38)]), .tint(.sage), weight: 0.75, isShaded: false),
        .line(Route.round(50, 50, 46) + Route.corners([(96, 50)])),
    ])
}
