import AVFoundation
import CoreGraphics
import WispCanvas

/// Writes the frames of a film into a file, as fast as they can be drawn. H.264 with AAC plays everywhere.
struct FilmWriter {
    private enum Rate {
        /// Enough for thin lines on plain paper at 60 frames a second. A quiet picture takes far less.
        static let bitsPerPixel = 5.0
        static let mostBits = 24_000_000
        /// Seconds from one whole picture to the next, so that a player can jump in the film.
        static let whole = 1.0
    }

    /// Seconds for which one picture stands while nothing changes.
    private static let longestHold = 0.1
    /// While the encoder is busy.
    private static let breath: Duration = .milliseconds(1)

    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let pictures: AVAssetWriterInputPixelBufferAdaptor
    private let sound: FilmSound?
    private let frames: FilmFrames
    private let timeline: FilmTimeline

    init(_ frames: FilmFrames, _ timeline: FilmTimeline, saying narration: Narration?, title: String, to file: URL) throws {
        (self.frames, self.timeline) = (frames, timeline)
        writer = try AVAssetWriter(url: file, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        writer.metadata = [Self.note(.commonIdentifierTitle, title), Self.note(.commonIdentifierSoftware, "Wisp")]
        video = AVAssetWriterInput(mediaType: .video, outputSettings: Self.settings(frames, timeline))
        video.expectsMediaDataInRealTime = false
        pictures = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: frames.width,
            kCVPixelBufferHeightKey as String: frames.height, kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        sound = try narration.map { try FilmSound($0, lead: FilmTimeline.lead, seconds: timeline.seconds) }
        for input in [video, sound?.input].compactMap({ $0 }) {
            guard writer.canAdd(input) else { throw SaveProblem.notSaved("This Mac cannot write such a video.") }
            writer.add(input)
        }
    }

    /// `onProgress` gets the part that is done, about a hundred times. Nothing is left in the file when this throws.
    func write(onProgress: (Double) -> Void) async throws {
        guard writer.startWriting() else { throw problem }
        writer.startSession(atSourceTime: .zero)
        do {
            try await writeFrames(onProgress)
            // Before the rest of the sound, which would wait for more pictures.
            video.markAsFinished()
            while let sound, !sound.isDone { try await wait { sound.isDone } }
        } catch {
            writer.cancelWriting()
            throw error
        }
        writer.endSession(atSourceTime: time(timeline.moments.count))
        await writer.finishWriting()
        guard writer.status == .completed else { throw problem }
        try Task.checkCancellation()
        onProgress(1)
    }

    /// A picture that stays is only stored now and then, or a long answer would take as long as a long movement.
    private func writeFrames(_ onProgress: (Double) -> Void) async throws {
        let mostSkipped = Int((Self.longestHold * Double(timeline.framesPerSecond)).rounded())
        var (shown, buffer, last, percent): (FilmMoment?, CVPixelBuffer?, Int, Int) = (nil, nil, 0, 0)
        for (index, moment) in timeline.moments.enumerated() where moment != shown || index - last >= mostSkipped {
            try Task.checkCancellation()
            if moment != shown || buffer == nil { (shown, buffer) = (moment, try autoreleasepool { try picture(of: moment) }) }
            try await wait { video.isReadyForMoreMediaData }
            guard let buffer, pictures.append(buffer, withPresentationTime: time(index)) else { throw problem }
            last = index
            let done = index * 100 / timeline.moments.count
            guard done > percent else { continue }
            percent = done
            onProgress(Double(done) / 100)
        }
    }

    /// Hands over sound meanwhile: the encoder takes no more pictures when the sound is far behind.
    private func wait(until isReady: () -> Bool) async throws {
        while true {
            guard writer.status == .writing else { throw problem }
            let isFed = try sound?.feed() ?? false
            if isReady() { return }
            if !isFed { try await Task.sleep(for: Self.breath) }
        }
    }

    private func picture(of moment: FilmMoment) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        guard let pool = pictures.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let buffer = made else { throw problem }
        Self.colors.forEach { CVBufferSetAttachment(buffer, $0, $1, .shouldPropagate) }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = FilmFrames.context(
            width: frames.width, height: frames.height, data: CVPixelBufferGetBaseAddress(buffer), bytesPerRow: CVPixelBufferGetBytesPerRow(buffer)
        ) else { throw SaveProblem.noPicture }
        frames.draw(moment, in: context)
        return buffer
    }

    private func time(_ frame: Int) -> CMTime { CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(timeline.framesPerSecond)) }
    private var problem: SaveProblem { .notSaved(writer.error?.localizedDescription ?? "The video could not be written.") }
}

// MARK: - Form of the file

private extension FilmWriter {
    /// The numbers of the picture are those of sRGB, and the file says so. A player that does not look shows them unchanged.
    static var curve: (setting: String, buffer: CFString) {
        guard #available(macOS 15, *) else { return (AVVideoTransferFunction_ITU_R_709_2, kCVImageBufferTransferFunction_ITU_R_709_2) }
        return (AVVideoTransferFunction_IEC_sRGB, kCVImageBufferTransferFunction_sRGB)
    }

    static var colors: [(CFString, CFString)] {
        [
            (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2), (kCVImageBufferTransferFunctionKey, curve.buffer),
            (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
        ]
    }

    static func settings(_ frames: FilmFrames, _ timeline: FilmTimeline) -> [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: frames.width, AVVideoHeightKey: frames.height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: curve.setting,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: min(Rate.mostBits, Int(Double(frames.width * frames.height) * Rate.bitsPerPixel)),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoMaxKeyFrameIntervalDurationKey: Rate.whole,
                AVVideoExpectedSourceFrameRateKey: timeline.framesPerSecond,
            ] as [String: Any],
        ]
    }

    static func note(_ name: AVMetadataIdentifier, _ text: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        (item.identifier, item.value, item.extendedLanguageTag) = (name, text as NSString, "und")
        return item
    }
}
