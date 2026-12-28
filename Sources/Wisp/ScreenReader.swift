import Foundation
import OSLog
import Vision
import WispCore

/// Reads the words on a picture of a screen, on this Mac and in some tenths of a second, so call it off the main thread. Nothing is kept or sent.
enum ScreenReader {
    private static let log = Logger(subsystem: "com.valen.wisp", category: "screen words")

    /// Nil when it cannot be read. The marks then stay where Claude put them.
    static func words(on image: ScreenImage) -> ReadPage? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // It would make other words of names and numbers.
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(data: image.jpeg).perform([request])
        } catch {
            log.error("Could not read the words on a screen: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        let size = CGSize(width: image.size.width, height: image.size.height)
        return ReadPage(size: size, lines: (request.results ?? []).compactMap { $0.topCandidates(1).first }.map { words(of: $0, on: size) })
    }

    private static func words(of line: VNRecognizedText, on size: CGSize) -> [ReadWord] {
        line.string.split(whereSeparator: \.isWhitespace).compactMap { word in
            // A word without a place is no use here, and the others still are.
            guard let box = try? line.boundingBox(for: word.startIndex ..< word.endIndex)?.boundingBox else { return nil }
            return ReadWord(String(word), CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width, height: box.height * size.height))
        }
    }
}
