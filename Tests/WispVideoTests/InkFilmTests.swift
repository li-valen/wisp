import AVFoundation
import WispVisuals
import XCTest
@testable import WispVideo

final class InkFilmTests: XCTestCase {
    private func order(_ answer: String = Answer.slide, title: String = "Dot", scale: CGFloat = 1, style: VideoOrder.Style = .ink) throws -> VideoOrder {
        VideoOrder(try scene(answer), title: title, style: style, scale: scale, framesPerSecond: 30, rest: 0.2)
    }

    private func made(_ order: VideoOrder, _ film: InkFilm) async -> [VideoProgress] {
        var all: [VideoProgress] = []
        for await progress in film.progress(of: order) { all.append(progress) }
        return all
    }


    private func frame(_ asset: AVURLAsset, at time: Double) async throws -> CGImage {
        let reader = AVAssetImageGenerator(asset: asset)
        (reader.requestedTimeToleranceBefore, reader.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await reader.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
    }

    func testAFilmCanBePlayed() async throws {
        let folder = Folder()
        let order = try order(scale: 2)
        let progress = await made(order, InkFilm(into: folder.saving))
        guard case let .done(url)? = progress.last else { return XCTFail("\(progress.suffix(1))") }
        XCTAssertEqual(try folder.files(), ["Dot.mp4"])

        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let (size, shortest) = try await track.load(.naturalSize, .minFrameDuration)
        XCTAssertEqual(size, CGSize(width: 1280, height: 1000))
        XCTAssertEqual(shortest.seconds, 1 / 30, accuracy: 0.001)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 1.3, accuracy: 0.05)
        let sound = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertTrue(sound.isEmpty)
    }

    func testTheColorsOfThePaperSurvive() async throws {
        let folder = Folder()
        let order = try order(scale: 2)
        let progress = await made(order, InkFilm(into: folder.saving))
        guard case let .done(url)? = progress.last else { return XCTFail("\(progress.suffix(1))") }
        let last = try await frame(AVURLAsset(url: url), at: 1.25)
        let still = try BoardPicture(.stage(try scene(Answer.slide)), title: "").image(scale: 2)
        for (x, y) in [(640, 500), (300, 300), (1000, 900)] { XCTAssertLessThanOrEqual(difference(last.color(x, y), still.color(x, y)), 8, "at \(x), \(y)") }
    }

    func testProgressGoesUpToTheEnd() async throws {
        let folder = Folder()
        let progress = await made(try order(), InkFilm(into: folder.saving))
        let parts = progress.compactMap { if case let .making(part) = $0 { part } else { nil } }
        XCTAssertEqual(parts, parts.sorted())
        XCTAssertEqual(parts.first, 0)
        XCTAssertGreaterThan(parts.count, 5)
        XCTAssertLessThanOrEqual(parts.count, 102)
    }

    func testTheVoiceIsInTheFilm() async throws {
        let folder = Folder()
        let film = InkFilm(into: folder.saving) { try narration(["Here is a line with a dot.", "The dot came all the way along it."]) }
        let progress = await made(try order(Answer.spoken), film)
        guard case let .done(url)? = progress.last else { return XCTFail("\(progress.suffix(1))") }
        let asset = AVURLAsset(url: url)
        let loaded = try await asset.loadTracks(withMediaType: .audio)
        let sound = try XCTUnwrap(loaded.first)
        let (heard, whole) = (try await sound.load(.timeRange).duration.seconds, try await asset.load(.duration).seconds)
        XCTAssertEqual(heard, whole, accuracy: 0.1)
        XCTAssertEqual(whole, FilmTimeline.lead + 2 + 0.2, accuracy: 0.1)
        let levels = try await loudness(of: asset, sound)
        // The first sound is where the steps count it from, to a frame or two.
        let start = try XCTUnwrap(levels.firstIndex { $0 > 0.1 })
        XCTAssertEqual(Double(start) / 100, FilmTimeline.lead, accuracy: 0.03)
    }

    /// The loudest sample in each hundredth of a second.
    private func loudness(of asset: AVURLAsset, _ track: AVAssetTrack) async throws -> [Float] {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48_000,
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            samples += try block.dataBytes().withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        return stride(from: 0, to: samples.count, by: 480).map { samples[$0 ..< min($0 + 480, samples.count)].map(abs).max() ?? 0 }
    }

    func testAFilmThatIsCancelledLeavesNothing() async throws {
        let folder = Folder()
        let long = VideoOrder(try scene(Answer.slide), title: "Long", scale: 3, rest: 30)
        let film = InkFilm(into: folder.saving)
        let watcher = Task { for await progress in film.progress(of: long) { if case .making(let part) = progress, part > 0.02 { break } } }
        await watcher.value
        // The next one only starts when the cancelled one has cleaned up.
        let next = await made(try order(title: "Next"), film)
        guard case .done? = next.last else { return XCTFail("\(next.suffix(1))") }
        XCTAssertEqual(try folder.files(), ["Next.mp4"])
    }

    func testOneFilmAtATime() async throws {
        let folder = Folder()
        let film = InkFilm(into: folder.saving)
        let (first, second) = (try order(title: "One", scale: 2), try order(title: "Two"))
        async let one = made(first, film)
        try await Task.sleep(for: .milliseconds(30))
        async let two = made(second, film)
        let (firsts, seconds) = await (one, two)
        XCTAssertFalse(firsts.contains(.waiting))
        XCTAssertEqual(seconds.first, .waiting)
        XCTAssertEqual(try folder.files(), ["One.mp4", "Two.mp4"])
    }

    func testWhatCannotBeFilmedIsSaid() async throws {
        let folder = Folder()
        let still = await made(try order(Answer.still), InkFilm(into: folder.saving))
        XCTAssertEqual(still.last, .failed("Nothing on this board moves, so there is no video of it."))
        let other = await made(try order(style: .manim), InkFilm(into: folder.saving))
        guard case .failed? = other.last else { return XCTFail() }
        struct NoVoice: LocalizedError { var errorDescription: String? { "The voice is gone." } }
        let mute = await made(try order(), InkFilm(into: folder.saving) { throw NoVoice() })
        XCTAssertEqual(mute.last, .failed("The voice is gone."))
        XCTAssertEqual(try folder.files(), [])
    }
}
