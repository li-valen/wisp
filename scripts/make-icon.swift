// Draws the Wisp app icon and writes it as an .icns file.
//
//   swift scripts/make-icon.swift <output-folder>
//
// Leaves <output-folder>/AppIcon.icns and the PNGs it was made from in <output-folder>/AppIcon.iconset.
//
// The icon is the ember in warm ink on a tile of cream paper. A script cannot import WispCanvas, so the pen below is a short
// version of the one in Sources/WispCanvas/InkStroke.swift: the same nib, the same slow waves, the same run past the start.

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Palette

enum Palette {
    static let coral = color(0xFF6B4A)
    static let cream = color(0xFFF4E8)
    /// The far corner of the paper, for a slight fall of light.
    static let creamShade = color(0xFDEBDA)
    static let plum = color(0x2A1A2E)
    static let edge = color(0x2A1A2E, alpha: 0.14)

    private static func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

// MARK: - Layout

/// Proportions are fractions of the icon's side.
struct IconLayout {
    private let tileInset: CGFloat
    let emberHeight: CGFloat
    /// Size of the core, as a part of the ember.
    let coreScale: CGFloat
    /// Weight of the pen, as a part of the ember's height.
    let penWeight: CGFloat
    let hasDetail: Bool

    /// Follows Apple's macOS icon grid: an 824 pt tile on a 1024 pt canvas.
    static let regular = IconLayout(tileInset: 100.0 / 1024, emberHeight: 0.53, coreScale: 0.42, penWeight: 0.062, hasDetail: true)
    /// At 16 and 32 pixels the ember, its core and the pen grow, and the shadow goes, so the shape stays readable.
    static let small = IconLayout(tileInset: 0.03, emberHeight: 0.74, coreScale: 0.46, penWeight: 0.085, hasDetail: false)

    static let largestSmallSize = 32

    static func forPixels(_ pixels: Int) -> IconLayout {
        pixels <= largestSmallSize ? .small : .regular
    }

    /// The tile on whole pixels. An edge that falls between two of them turns into a grey border at small sizes.
    func tile(side: CGFloat) -> CGRect {
        let inset = (side * tileInset).rounded()
        return CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: inset, dy: inset)
    }
}

// MARK: - Shapes

/// The ember is drawn 100 units high and then set to size. It stands upright and has the colors, the core and the slip of
/// `EmberDrawing` in Theme.swift, so that the icon, the menu bar, the panel and the companion are one character.
enum Ember {
    static let frame = CGRect(x: 0, y: 0, width: 75, height: 100)
    /// How far the marker is off the line.
    static let slip = CGVector(dx: 3.4, dy: 5)
    /// How far the core sits below the middle.
    static let coreDrop: CGFloat = 0.15

    /// The same shape as `EmberShape` in Theme.swift, with y growing downward.
    private static func path(in rect: CGRect) -> CGPath {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        let path = CGMutablePath()
        path.move(to: at(0.42, 0.07))
        path.addQuadCurve(to: at(0.59, 0.06), control: at(0.50, -0.04))
        path.addCurve(to: at(1.00, 0.63), control1: at(0.70, 0.24), control2: at(1.00, 0.40))
        path.addCurve(to: at(0.50, 1.00), control1: at(1.00, 0.84), control2: at(0.78, 1.00))
        path.addCurve(to: at(0.00, 0.63), control1: at(0.22, 1.00), control2: at(0.00, 0.84))
        path.addCurve(to: at(0.42, 0.07), control1: at(0.00, 0.38), control2: at(0.40, 0.34))
        path.closeSubpath()
        return path
    }

    static let body = PenRound.softened(path(in: frame), by: 5.5)

    /// A smaller ember that sits low in the belly of the whole one.
    static func inner(scale: CGFloat, drop: CGFloat) -> CGPath {
        let inset = (1 - scale) / 2
        return PenRound.softened(
            path(in: frame.insetBy(dx: frame.width * inset, dy: frame.height * inset).offsetBy(dx: 0, dy: frame.height * drop))
        )
    }
}

// MARK: - Pen

/// One round of the pen along a closed line. Lengths are in units of a drawing 100 high, so every size gets the same line.
struct PenRound {
    let weight: CGFloat
    var wobble: CGFloat = 1.1
    /// Thickness where the pen comes down, as a part of the weight.
    var entry: CGFloat = 0.4
    /// How long it takes to come down, and to lift off again.
    var taper: CGFloat = 23
    /// How far the pen runs on past its start. It stays on its own line, and it lifts off only where the start has reached
    /// its full weight, so the overlap shows neither a notch nor a dent.
    var overshoot: CGFloat { taper * 2 }
    /// Where the slow waves of the line start.
    var phase: CGFloat = 1.3

    private static let spacing: CGFloat = 2.5
    private static let nibAngle: CGFloat = -0.7
    private static let nibContrast: CGFloat = 0.24

    /// The filled shape of the stroke around `outline`, which runs clockwise and starts where the pen does.
    func path(around outline: CGPath) -> CGPath {
        let ring = Self.samples(of: outline)
        let extra = Int(overshoot / Self.spacing)
        let route = (0...ring.count + extra).map { ring[$0 % ring.count] }
        let (once, length) = (CGFloat(ring.count) * Self.spacing, CGFloat(route.count - 1) * Self.spacing)
        let sides = route.indices.map { index -> (left: CGPoint, right: CGPoint) in
            let (place, normal) = (CGFloat(index) * Self.spacing, Self.normal(of: route, at: index))
            let away = wave(place / once, 2, phase) * wobble
            let half = halfWidth(at: place, of: length, normal: normal) * (1 + 0.1 * wave(place / once, 3, phase + 2))
            func beside(_ distance: CGFloat) -> CGPoint {
                CGPoint(x: route[index].x + normal.dx * distance, y: route[index].y + normal.dy * distance)
            }
            return (beside(away + half), beside(away - half))
        }
        return Self.closed(sides.map(\.left) + sides.map(\.right).reversed())
    }

    private func halfWidth(at place: CGFloat, of length: CGFloat, normal: CGVector) -> CGFloat {
        func rise(_ value: CGFloat) -> CGFloat {
            let part = max(0, min(1, value))
            return part * part * (3 - 2 * part)
        }
        let nib = 1 - Self.nibContrast / 2 + Self.nibContrast * abs(normal.dx * cos(Self.nibAngle) + normal.dy * sin(Self.nibAngle))
        return weight / 2 * nib * (entry + (1 - entry) * rise(place / taper)) * rise((length - place) / taper)
    }

    /// `count` slow waves for each time around, so that the second time follows the first.
    private func wave(_ turn: CGFloat, _ count: CGFloat, _ phase: CGFloat) -> CGFloat {
        0.84 * sin(turn * count * 2 * .pi + phase) + 0.16 * sin(turn * count * 4 * .pi + phase * 3)
    }

    /// To the left of the way the line runs, which is outward on a clockwise round.
    private static func normal(of line: [CGPoint], at index: Int) -> CGVector {
        let (before, after) = (line[max(index - 1, 0)], line[min(index + 1, line.count - 1)])
        let length = max(hypot(after.x - before.x, after.y - before.y), 0.0001)
        return CGVector(dx: (after.y - before.y) / length, dy: (before.x - after.x) / length)
    }

    /// The same closed shape without its small corners.
    static func softened(_ outline: CGPath, by spacing: CGFloat = 4) -> CGPath { closed(samples(of: outline, spacing: spacing)) }

    /// Points at even distances along a closed path.
    private static func samples(of outline: CGPath, spacing: CGFloat = Self.spacing) -> [CGPoint] {
        var corners: [CGPoint] = []
        outline.flattened(threshold: 0.02).applyWithBlock { element in
            if element.pointee.type != .closeSubpath { corners.append(element.pointee.points[0]) }
        }
        var (points, due) = ([CGPoint](), CGFloat(0))
        for (from, to) in zip(corners, corners.dropFirst() + corners.prefix(1)) {
            let length = hypot(to.x - from.x, to.y - from.y)
            while due < length {
                points.append(CGPoint(x: from.x + (to.x - from.x) * due / length, y: from.y + (to.y - from.y) * due / length))
                due += spacing
            }
            due -= length
        }
        return points
    }

    /// A smooth closed curve through the middles between the points.
    private static func closed(_ points: [CGPoint]) -> CGPath {
        func middle(_ index: Int) -> CGPoint {
            let (point, next) = (points[index % points.count], points[(index + 1) % points.count])
            return CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2)
        }
        let path = CGMutablePath()
        path.move(to: middle(0))
        for index in 1...points.count { path.addQuadCurve(to: middle(index), control: points[index % points.count]) }
        path.closeSubpath()
        return path
    }
}

// MARK: - Drawing

enum IconError: Error, CustomStringConvertible {
    case usage
    case drawing(Int)
    case writing(String)
    case iconutil(Int32)

    var description: String {
        switch self {
        case .usage: return "usage: swift scripts/make-icon.swift <output-folder>"
        case .drawing(let pixels): return "could not draw the icon at \(pixels) pixels"
        case .writing(let name): return "could not write \(name)"
        case .iconutil(let status): return "iconutil failed with status \(status)"
        }
    }
}

extension CGContext {
    func fill(_ path: CGPath, _ color: CGColor) {
        addPath(path)
        setFillColor(color)
        fillPath()
    }
}

func drawTile(in context: CGContext, side: CGFloat, layout: IconLayout, pixels: Int) throws {
    let rect = layout.tile(side: side)
    let tile = Path(roundedRect: rect, cornerRadius: rect.width * 0.225, style: .continuous).cgPath

    context.saveGState()
    if layout.hasDetail {
        // Shadows ignore the flipped axis, so this one still falls down.
        context.setShadow(offset: CGSize(width: 0, height: -side * 0.01), blur: side * 0.022, color: CGColor(gray: 0, alpha: 0.35))
    }
    context.fill(tile, Palette.cream)
    context.restoreGState()

    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let light = CGGradient(colorsSpace: space, colors: [Palette.cream, Palette.creamShade] as CFArray, locations: [0, 1])
    else { throw IconError.drawing(pixels) }
    context.saveGState()
    context.addPath(tile)
    context.clip()
    context.drawLinearGradient(light, start: rect.origin, end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
    if layout.hasDetail {
        context.addPath(tile)
        context.setStrokeColor(Palette.edge)
        // Half of it is clipped away.
        context.setLineWidth(max(side * 0.006, 2))
        context.strokePath()
    }
    context.restoreGState()
}

/// Marker first, each color a touch off the line, then ink.
func drawEmber(in context: CGContext, side: CGFloat, layout: IconLayout) {
    let size = side * layout.emberHeight / Ember.frame.height
    context.saveGState()
    defer { context.restoreGState() }
    context.translateBy(x: side / 2, y: side / 2)
    context.scaleBy(x: size, y: size)
    context.translateBy(x: -Ember.frame.midX, y: -Ember.frame.midY)

    var slip = layout.hasDetail ? CGAffineTransform(translationX: Ember.slip.dx, y: Ember.slip.dy) : .identity
    context.fill(Ember.body.copy(using: &slip) ?? Ember.body, Palette.coral)
    context.fill(Ember.inner(scale: layout.coreScale, drop: Ember.coreDrop), Palette.cream)
    context.fill(PenRound(weight: layout.penWeight * 100).path(around: Ember.body), Palette.plum)
}

func renderIcon(pixels: Int) throws -> CGImage {
    let layout = IconLayout.forPixels(pixels)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw IconError.drawing(pixels) }
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: 1, y: -1)
    try drawTile(in: context, side: CGFloat(pixels), layout: layout, pixels: pixels)
    drawEmber(in: context, side: CGFloat(pixels), layout: layout)
    guard let image = context.makeImage() else { throw IconError.drawing(pixels) }
    return image
}

// MARK: - Files

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw IconError.writing(url.lastPathComponent) }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw IconError.writing(url.lastPathComponent) }
}

func writeIconset(to folder: URL) throws {
    let files = FileManager.default
    if files.fileExists(atPath: folder.path) { try files.removeItem(at: folder) }
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        let name = "icon_\(points)x\(points)"
        try writePNG(renderIcon(pixels: points), to: folder.appendingPathComponent("\(name).png"))
        try writePNG(renderIcon(pixels: points * 2), to: folder.appendingPathComponent("\(name)@2x.png"))
    }
}

func convertToICNS(_ iconset: URL, output: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["--convert", "icns", "--output", output.path, iconset.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw IconError.iconutil(process.terminationStatus) }
}

func run() throws {
    guard CommandLine.arguments.count == 2 else { throw IconError.usage }
    let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let iconset = folder.appendingPathComponent("AppIcon.iconset", isDirectory: true)
    try writeIconset(to: iconset)
    try convertToICNS(iconset, output: folder.appendingPathComponent("AppIcon.icns"))
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("make-icon: \(error)\n".utf8))
    exit(1)
}
