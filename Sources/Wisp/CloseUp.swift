import CoreGraphics
import os
import ScreenCaptureKit
import WispCore

/// A sharp picture of the place that the person marked. The picture of the whole screen is made smaller to be sent, so small type
/// is hard to read in it.
enum CloseUp {
    /// Around the mark, in points.
    private static let margin: CGFloat = 24
    /// More of the display than this is no close-up any more.
    private static let largestShare: CGFloat = 0.6
    private static let longestEdge: CGFloat = 1000
    private static let log = Logger(subsystem: "com.valen.wisp", category: "close-up")

    /// Takes and encodes them all at the same time. One that fails is left out: the whole picture shows the same place.
    static func pictures(of places: [(number: Int, area: CGRect)], from shots: [Shot]) async -> [ScreenImage] {
        await withTaskGroup(of: (Int, ScreenImage?).self) { group in
            for (number, area) in places {
                guard let (part, take) = part(of: area, on: shots) else { continue }
                group.addTask { (number, await picture(of: part, number: number, take)) }
            }
            let taken = await group.reduce(into: [(Int, ScreenImage)]()) { all, next in
                if let image = next.1 { all.append((next.0, image)) }
            }
            return taken.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// What to take of which display, in points from its top left corner.
    private static func part(of area: CGRect, on shots: [Shot]) -> (CGRect, Shot.Part)? {
        guard let shot = shots.max(by: { $0.displayFrame.intersection(area).area < $1.displayFrame.intersection(area).area }),
              let take = shot.takePart, let marked = PictureSpace.part(of: area, on: shot.displayFrame),
              marked.area <= shot.displayFrame.area * largestShare else { return nil }
        return PictureSpace.part(of: area.insetBy(dx: -margin, dy: -margin), on: shot.displayFrame).map { ($0, take) }
    }

    private static func picture(of part: CGRect, number: Int, _ take: Shot.Part) async -> ScreenImage? {
        do {
            let picture = try await take(part)
            let size = PixelSize(width: picture.width, height: picture.height)
            return ScreenImage(jpeg: try ScreenCapture.jpeg(from: picture), label: TraceNote.label(forCloseUp: number), size: size)
        } catch {
            // Only what kind of failure it was. The picture of the whole screen reports one that matters.
            log.error("A close-up is missing: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    // MARK: The real screen

    /// The part in whole pixels of the display, and the size it is sent at.
    static func frame(of part: CGRect, scale: CGFloat) -> (source: CGRect, size: PixelSize) {
        let pixels = CGRect(x: part.minX * scale, y: part.minY * scale, width: part.width * scale, height: part.height * scale).integral
        let shrink = min(1, longestEdge / max(pixels.width, pixels.height, 1))
        return (
            CGRect(x: pixels.minX / scale, y: pixels.minY / scale, width: pixels.width / scale, height: pixels.height / scale),
            PixelSize(width: max(Int((pixels.width * shrink).rounded()), 1), height: max(Int((pixels.height * shrink).rounded()), 1))
        )
    }

    /// Without the pointer, which would cover what was circled.
    static func picture(of part: CGRect, on filter: SCContentFilter) async throws -> CGImage {
        let (source, size) = frame(of: part, scale: CGFloat(filter.pointPixelScale))
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = source
        (configuration.width, configuration.height) = (size.width, size.height)
        configuration.showsCursor = false
        configuration.colorSpaceName = CGColorSpace.sRGB
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}
