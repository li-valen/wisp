import CoreGraphics
import os
import ReflexCore
import Vision

/// Apple's recognizer. Nothing leaves the Mac, and nothing that it reads is logged.
public struct VisionReader: TextRecognizing {
    private static let log = Logger(subsystem: "com.valen.wisp", category: "reflex")

    public init() {}

    public func texts(in image: CGImage, isFast: Bool) -> [(text: String, box: CGRect)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = isFast ? .fast : .accurate
        // It would turn a word of a game into one that it knows better.
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch {
            Self.log.error("Reading failed: \((error as NSError).code)")
            return []
        }
        let size = CGSize(width: image.width, height: image.height)
        return (request.results ?? []).flatMap { line in
            guard let best = line.topCandidates(1).first else { return [(text: String, box: CGRect)]() }
            return isFast ? Self.words(of: best, size) : [(best.string, Self.place(line.boundingBox, size))]
        }
    }

    private static func words(of line: VNRecognizedText, _ size: CGSize) -> [(text: String, box: CGRect)] {
        line.string.split(separator: " ").compactMap { word in
            guard let box = try? line.boundingBox(for: word.startIndex..<word.endIndex) else { return nil }
            return (String(word), place(box.boundingBox, size))
        }
    }

    /// Vision counts from the bottom, from 0 to 1.
    private static func place(_ box: CGRect, _ size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width, height: box.height * size.height)
    }
}
