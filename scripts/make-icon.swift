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
    let tileInset: CGFloat
    let emberHeight: CGFloat
    let coreScale: CGFloat
    /// Weight of the pen, as a part of the ember's height.
    let penWeight: CGFloat
    let hasDetail: Bool

    /// Follows Apple's macOS icon grid: an 824 pt tile on a 1024 pt canvas.
    static let regular = IconLayout(tileInset: 100.0 / 1024, emberHeight: 0.52, coreScale: 0.36, penWeight: 0.066, hasDetail: true)
    /// At 16 and 32 pixels the ember, its core and the pen grow, and the shadow goes, so the shape stays readable.
    static let small = IconLayout(tileInset: 0.04, emberHeight: 0.7, coreScale: 0.4, penWeight: 0.1, hasDetail: false)

    static let largestSmallSize = 32

    static func forPixels(_ pixels: Int) -> IconLayout {
        pixels <= largestSmallSize ? .small : .regular
    }
}

// MARK: - Shapes

/// Everything is drawn with y growing downward. The tip leans right, as if in a light draft.
func emberPath(in rect: CGRect) -> CGPath {
    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: rect.minX + x * rect.width, y: rect.maxY - y * rect.height)
    }
    let path = CGMutablePath()
    path.move(to: at(0.50, 0))
    path.addCurve(to: at(0, 0.38), control1: at(0.22, 0), control2: at(0, 0.165))
    path.addCurve(to: at(0.585, 0.965), control1: at(0, 0.63), control2: at(0.39, 0.735))
    path.addCurve(to: at(0.70, 0.945), control1: at(0.625, 1.015), control2: at(0.672, 1.005))
    path.addCurve(to: at(1, 0.38), control1: at(0.785, 0.765), control2: at(1, 0.61))
    path.addCurve(to: at(0.50, 0), control1: at(1, 0.165), control2: at(0.78, 0))
    path.closeSubpath()
    return path
}

let emberAspect: CGFloat = 0.76

func emberRect(side: CGFloat, layout: IconLayout) -> CGRect {
    let height = side * layout.emberHeight
    let width = height * emberAspect
    return CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height)
}

/// The core is a disc that sits low in the belly of the ember.
func coreRect(in ember: CGRect, layout: IconLayout) -> CGRect {
    let diameter = ember.width * layout.coreScale
    return CGRect(x: ember.midX - diameter / 2, y: ember.maxY - ember.height * 0.36 - diameter / 2, width: diameter, height: diameter)
}

// MARK: - Pen

/// One round of the pen along a closed line. Lengths are in units of a drawing 100 high, so every size gets the same line.
struct PenRound {
    let weight: CGFloat
    var wobble: CGFloat = 1.1
    var overshoot: CGFloat = 15
    var drift: CGFloat = 3
    /// Thickness at the two ends, as a part of the weight.
    var ends: (entry: CGFloat, exit: CGFloat) = (0.5, 0.25)
    var taper: CGFloat = 20
    /// Where on the line the pen starts, and where its slow waves do.
    var start: CGFloat = 0
    var phase: CGFloat = 0

    private static let spacing: CGFloat = 2.5
    private static let nibAngle: CGFloat = -0.7
    private static let nibContrast: CGFloat = 0.24

    /// The filled shape of the stroke around `outline`, which runs clockwise.
    func path(around outline: CGPath) -> CGPath {
        let ring = Self.samples(of: outline)
        let first = Int(start * CGFloat(ring.count))
        let extra = Int(overshoot / Self.spacing)
        let route = (0...ring.count + extra).map { ring[(first + $0) % ring.count] }
        let length = CGFloat(route.count - 1) * Self.spacing
        let sides = route.indices.map { index -> (left: CGPoint, right: CGPoint) in
            let (place, normal) = (CGFloat(index) * Self.spacing, Self.normal(of: route, at: index))
            let past = max(0, CGFloat(index - (route.count - extra * 2))) / CGFloat(extra * 2)
            let away = wave(place, 62, phase) * wobble + past * drift
            let half = halfWidth(at: place, of: length, normal: normal)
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
        let entry = ends.entry + (1 - ends.entry) * rise(place / taper)
        let exit = ends.exit + (1 - ends.exit) * rise((length - place) / taper)
        return weight / 2 * nib * (1 + 0.1 * wave(place, 47, phase + 2)) * entry * exit
    }

    private func wave(_ place: CGFloat, _ length: CGFloat, _ phase: CGFloat) -> CGFloat {
        0.84 * sin(place / length * 2 * .pi + phase) + 0.16 * sin(place / length * 4.2 * .pi + phase * 3)
    }

    /// To the left of the way the line runs, which is outward on a clockwise round.
    private static func normal(of line: [CGPoint], at index: Int) -> CGVector {
        let (before, after) = (line[max(index - 1, 0)], line[min(index + 1, line.count - 1)])
        let length = max(hypot(after.x - before.x, after.y - before.y), 0.0001)
        return CGVector(dx: (after.y - before.y) / length, dy: (before.x - after.x) / length)
    }

    /// Points at even distances along a closed path.
    private static func samples(of outline: CGPath) -> [CGPoint] {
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
    let inset = side * layout.tileInset
    let rect = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: inset, dy: inset)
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
    context.addPath(tile)
    context.setStrokeColor(Palette.edge)
    // Half of it is clipped away.
    context.setLineWidth(max(side * 0.006, 2))
    context.strokePath()
    context.restoreGState()
}

/// Marker first, a touch off the line, then ink.
func drawEmber(in context: CGContext, side: CGFloat, layout: IconLayout) {
    let place = emberRect(side: side, layout: layout)
    context.saveGState()
    defer { context.restoreGState() }
    context.translateBy(x: place.minX, y: place.minY)
    context.scaleBy(x: place.height / 100, y: place.height / 100)

    let ember = CGRect(x: 0, y: 0, width: 100 * emberAspect, height: 100)
    let body = emberPath(in: ember)
    var slip = CGAffineTransform(translationX: layout.hasDetail ? 2.6 : 0, y: layout.hasDetail ? 3 : 0)
    context.fill(body.copy(using: &slip) ?? body, Palette.coral)
    context.fill(CGPath(ellipseIn: coreRect(in: ember, layout: layout), transform: nil), Palette.cream)
    context.fill(PenRound(weight: layout.penWeight * 100, start: 0.42).path(around: body), Palette.plum)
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
