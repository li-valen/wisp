// Draws the Wisp app icon and writes it as an .icns file.
//
//   swift scripts/make-icon.swift <output-folder>
//
// Leaves <output-folder>/AppIcon.icns and the PNGs it was made from in <output-folder>/AppIcon.iconset.

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Palette

struct RGB {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    init(_ hex: UInt32) {
        red = CGFloat((hex >> 16) & 0xFF) / 255
        green = CGFloat((hex >> 8) & 0xFF) / 255
        blue = CGFloat(hex & 0xFF) / 255
    }

    func color(alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

enum Palette {
    static let coral = RGB(0xFF6B4A)
    static let coralLight = RGB(0xFF9A72)
    static let coralDeep = RGB(0xE9492F)
    static let cream = RGB(0xFFF4E8)
    static let plum = RGB(0x2A1A2E)
    static let plumLight = RGB(0x4A2C4C)
}

// MARK: - Layout

/// Proportions are fractions of the icon's side, measured from its bottom-left corner.
struct IconLayout {
    let tileInset: CGFloat
    let emberHeight: CGFloat
    let coreScale: CGFloat
    let hasShadow: Bool

    /// Follows Apple's macOS icon grid: an 824 pt tile on a 1024 pt canvas.
    static let regular = IconLayout(tileInset: 100.0 / 1024, emberHeight: 0.54, coreScale: 0.36, hasShadow: true)
    /// At 16 and 32 pixels the ember and its core grow, and the shadow goes, so the shape stays readable.
    static let small = IconLayout(tileInset: 0.05, emberHeight: 0.7, coreScale: 0.44, hasShadow: false)

    static let largestSmallSize = 32

    static func forPixels(_ pixels: Int) -> IconLayout {
        pixels <= largestSmallSize ? .small : .regular
    }
}

// MARK: - Shapes

/// The ember in a unit square, tip up, y growing upward. The tip leans right, as if in a light draft.
func emberPath(in rect: CGRect) -> CGPath {
    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
    }
    let path = CGMutablePath()
    path.move(to: at(0.50, 0))
    path.addCurve(to: at(1, 0.38), control1: at(0.78, 0), control2: at(1, 0.165))
    path.addCurve(to: at(0.70, 0.945), control1: at(1, 0.61), control2: at(0.785, 0.765))
    path.addCurve(to: at(0.585, 0.965), control1: at(0.672, 1.005), control2: at(0.625, 1.015))
    path.addCurve(to: at(0, 0.38), control1: at(0.39, 0.735), control2: at(0, 0.63))
    path.addCurve(to: at(0.50, 0), control1: at(0, 0.165), control2: at(0.22, 0))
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
    let center = CGPoint(x: ember.midX, y: ember.minY + ember.height * 0.36)
    return CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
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

func gradient(_ colors: [CGColor], _ locations: [CGFloat], pixels: Int) throws -> CGGradient {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)
    else { throw IconError.drawing(pixels) }
    return gradient
}

func drawTile(in context: CGContext, side: CGFloat, layout: IconLayout, pixels: Int) throws {
    let inset = side * layout.tileInset
    let rect = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: inset, dy: inset)
    let tile = Path(roundedRect: rect, cornerRadius: rect.width * 0.225, style: .continuous).cgPath

    context.saveGState()
    if layout.hasShadow {
        context.setShadow(offset: CGSize(width: 0, height: -side * 0.01), blur: side * 0.022,
                          color: CGColor(gray: 0, alpha: 0.35))
    }
    context.addPath(tile)
    context.setFillColor(Palette.plum.color())
    context.fillPath()
    context.restoreGState()

    // The ember lights the plum around it, and the light falls off before the tile's edge.
    let glow = try gradient([Palette.coral.color(alpha: 0.34), Palette.plumLight.color(alpha: 0.55),
                             Palette.plum.color(alpha: 0)], [0, 0.5, 1], pixels: pixels)
    let center = CGPoint(x: rect.midX, y: rect.midY - rect.height * 0.06)
    context.saveGState()
    context.addPath(tile)
    context.clip()
    context.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center,
                               endRadius: rect.width * 0.56, options: [])
    context.restoreGState()
}

func drawEmber(in context: CGContext, side: CGFloat, layout: IconLayout, pixels: Int) throws {
    let ember = emberRect(side: side, layout: layout)
    let body = try gradient([Palette.coralDeep.color(), Palette.coral.color(), Palette.coralLight.color()],
                            [0, 0.45, 1], pixels: pixels)
    context.saveGState()
    context.addPath(emberPath(in: ember))
    context.clip()
    context.drawLinearGradient(body, start: CGPoint(x: ember.midX, y: ember.minY),
                               end: CGPoint(x: ember.midX, y: ember.maxY), options: [])

    let core = coreRect(in: ember, layout: layout)
    let halo = try gradient([Palette.cream.color(alpha: 0.5), Palette.coralLight.color(alpha: 0)],
                            [0, 1], pixels: pixels)
    let center = CGPoint(x: core.midX, y: core.midY)
    context.drawRadialGradient(halo, startCenter: center, startRadius: core.width * 0.4, endCenter: center,
                               endRadius: core.width * 1.05, options: [])
    context.restoreGState()

    context.setFillColor(Palette.cream.color())
    context.fillEllipse(in: core)
}

func renderIcon(pixels: Int) throws -> CGImage {
    let layout = IconLayout.forPixels(pixels)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw IconError.drawing(pixels) }
    try drawTile(in: context, side: CGFloat(pixels), layout: layout, pixels: pixels)
    try drawEmber(in: context, side: CGFloat(pixels), layout: layout, pixels: pixels)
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
