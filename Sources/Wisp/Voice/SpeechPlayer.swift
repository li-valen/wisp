import AVFoundation
import WispCore

/// Where sentences are heard.
@MainActor
protocol SpeechOutput: AnyObject {
    /// Called with each piece that was played to its end.
    var onPlayed: ((Int) -> Void)? { get set }
    /// Called when there is no way to be heard.
    var onFailure: ((Error) -> Void)? { get set }
    /// What is heard of it, and when. Nil if nobody knows.
    var played: PlayedSound? { get }
    /// Turns the sound on ahead of time, because some devices take a moment.
    func wake()
    func play(_ samples: [Float], id: Int)
    func pause()
    func resume()
    /// Silent at once, and everything is forgotten.
    func stop()
}

extension SpeechOutput { var played: PlayedSound? { nil } }

/// Plays a tape on the output device that macOS uses, and moves along when that changes.
@MainActor
final class SpeechPlayer: SpeechOutput {
    var onPlayed: ((Int) -> Void)?
    var onFailure: ((Error) -> Void)?
    let played: PlayedSound?

    private enum Timing {
        /// Shorter than a sound of speech, long enough not to click.
        static let fade = 0.008
        /// A running engine keeps the Mac from sleeping, so it only runs around an answer.
        static let restAfterWaking: Duration = .seconds(30)
        static let restAfterSpeech: Duration = .seconds(3)
    }

    private let tape: SpeechTape
    private let engine: SpeechEngine
    private let doneSignal: DispatchSourceUserDataAdd
    /// Pieces that were not played to their end yet.
    private var waiting = 0
    private var isPaused = false
    private var rest: Task<Void, Error>?

    init(sampleRate: Double, makeEngine: @escaping @Sendable () throws -> AVAudioEngine = { AVAudioEngine() }) {
        let tape = SpeechTape(fade: Int(sampleRate * Timing.fade))
        // The audio thread must not wait for anything. Signalling this source is safe there.
        let played = PlayedSound(sampleRate: sampleRate)
        self.played = played
        let signal = DispatchSource.makeUserDataAddSource(queue: .main)
        self.tape = tape
        doneSignal = signal
        engine = SpeechEngine(sampleRate: sampleRate, makeEngine: makeEngine) { output, time in
            if tape.read(into: output) { signal.add(data: 1) }
            played.play(UnsafeBufferPointer(output), at: time)
        }
        signal.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.reportPlayed() } }
        signal.activate()
    }

    deinit { doneSignal.cancel() }

    func wake() {
        engine.start { [weak self] error in self?.onFailure?(error) }
        restLater(after: Timing.restAfterWaking)
    }

    func play(_ samples: [Float], id: Int) {
        waiting += 1
        tape.append(SpeechTape.Piece(id: id, samples: samples))
        if !isPaused { wake() }
    }

    func pause() {
        isPaused = true
        tape.pause()
        restLater(after: Timing.restAfterSpeech)
    }

    func resume() {
        isPaused = false
        tape.resume()
        if waiting > 0 { wake() }
    }

    func stop() {
        tape.clear()
        (waiting, isPaused) = (0, false)
        restLater(after: Timing.restAfterSpeech)
    }

    private func reportPlayed() {
        let played = tape.takeDone()
        waiting = max(0, waiting - played.count)
        restLater(after: Timing.restAfterSpeech)
        played.forEach { onPlayed?($0) }
    }

    /// Turns the engine off after a while in which nothing is heard. The tape keeps its place without it.
    private func restLater(after wait: Duration) {
        rest?.cancel()
        guard waiting == 0 || isPaused else { return }
        rest = Task { [weak self] in
            try await Task.sleep(for: wait)
            try Task.checkCancellation()
            self?.engine.stop()
        }
    }
}

/// One audio engine at a time, on a queue of its own, because starting one can take a while.
final class SpeechEngine: @unchecked Sendable {
    /// With the moment in which the first sample is heard.
    typealias Reader = @Sendable (UnsafeMutableBufferPointer<Float>, ContinuousClock.Instant) -> Void

    private let sampleRate: Double
    private let makeEngine: @Sendable () throws -> AVAudioEngine
    private let read: Reader
    private let queue = DispatchQueue(label: "com.valen.wisp.voice", qos: .userInteractive)
    // Only used on the queue.
    private var engine: AVAudioEngine?
    private var changes: (any NSObjectProtocol)?
    private var onFailure: (@MainActor @Sendable (Error) -> Void)?

    init(sampleRate: Double, makeEngine: @escaping @Sendable () throws -> AVAudioEngine, read: @escaping Reader) {
        (self.sampleRate, self.makeEngine, self.read) = (sampleRate, makeEngine, read)
    }

    func start(onFailure: @escaping @MainActor @Sendable (Error) -> Void) {
        queue.async { [self] in
            self.onFailure = onFailure
            if engine?.isRunning != true { restart() }
        }
    }

    func stop() {
        queue.async { [self] in dropEngine() }
    }

    private func restart() {
        dropEngine()
        do {
            let engine = try makeEngine()
            try connect(engine)
            // macOS stops the engine when the output device changes. A new one takes the new device.
            changes = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
            ) { [weak self] _ in
                self?.queue.async { [weak self] in self?.deviceChanged() }
            }
            self.engine = engine
            try engine.start()
        } catch {
            dropEngine()
            guard let onFailure else { return }
            Task { @MainActor in onFailure(error) }
        }
    }

    private func connect(_ engine: AVAudioEngine) throws {
        // Without an output device the engine would not throw but end the app.
        let device = engine.outputNode.outputFormat(forBus: 0)
        guard device.sampleRate > 0, device.channelCount > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { throw SpeechEngineError.noOutput }
        let source = sourceNode(format: format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.prepare()
    }

    private func sourceNode(format: AVAudioFormat) -> AVAudioSourceNode {
        let read = read
        return AVAudioSourceNode(format: format) { _, time, _, buffers in
            // Not every device says when. Then it is a bit later than now, and always by as much.
            let start = Self.moment(of: time.pointee) ?? .now, buffers = UnsafeMutableAudioBufferListPointer(buffers)
            for buffer in buffers {
                read(UnsafeMutableBufferPointer(buffer), start)
            }
            return noErr
        }
    }

    private static func moment(of time: AudioTimeStamp) -> ContinuousClock.Instant? {
        guard time.mFlags.contains(.hostTimeValid) else { return nil }
        return .now + .seconds(AVAudioTime.seconds(forHostTime: time.mHostTime) - AVAudioTime.seconds(forHostTime: mach_absolute_time()))
    }

    private func deviceChanged() {
        guard let engine, !engine.isRunning else { return }
        restart()
    }

    private func dropEngine() {
        if let changes { NotificationCenter.default.removeObserver(changes) }
        changes = nil
        engine?.stop()
        engine = nil
    }
}

enum SpeechEngineError: Error { case noOutput }
