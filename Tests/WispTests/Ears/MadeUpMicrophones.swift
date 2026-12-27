import AVFoundation
import Combine
import CoreAudio
@testable import Wisp

/// Microphones that are plugged in and out by a test.
final class MadeUpMicrophones: @unchecked Sendable {
    static let builtIn = InputMicrophone(id: "built-in", name: "MacBook Pro Microphone")
    static let studio = InputMicrophone(id: "studio", name: "Studio Mic")
    static let airPods = InputMicrophone(id: "airpods", name: "AirPods Pro", isWireless: true)

    private let lock = NSLock()
    private var connected: [(number: AudioDeviceID, microphone: InputMicrophone)] = []
    private var standard: String?
    private var watchers: [UUID: @Sendable () -> Void] = [:]
    private var lastNumber: AudioDeviceID = 900_000  // no device of the Mac has it

    /// - Parameter standard: The one that macOS uses, or the first.
    init(_ microphones: [InputMicrophone] = [builtIn], standard: String? = nil) {
        microphones.forEach { connect($0) }
        self.standard = standard ?? microphones.first?.id
    }

    var watcherCount: Int { lock.withLock { watchers.count } }

    /// It gets another number each time, as on a Mac.
    func connect(_ microphone: InputMicrophone, isStandard: Bool = false) {
        lock.withLock {
            lastNumber += 1
            connected += [(lastNumber, microphone)]
            if isStandard { standard = microphone.id }
        }
        tell()
    }

    /// macOS goes on with another one.
    func disconnect(_ microphone: InputMicrophone) {
        lock.withLock {
            connected = connected.filter { $0.microphone.id != microphone.id }
            if standard == microphone.id { standard = connected.first?.microphone.id }
        }
        tell()
    }

    func makeStandard(_ microphone: InputMicrophone) {
        lock.withLock { standard = microphone.id }
        tell()
    }

    func number(of microphone: InputMicrophone) -> AudioDeviceID? { find(microphone.id) }

    private func tell() { lock.withLock { Array(watchers.values) }.forEach { $0() } }
    private func find(_ id: String?) -> AudioDeviceID? { lock.withLock { connected.first { $0.microphone.id == id }?.number } }

    var microphones: Microphones {
        Microphones(
            all: { self.lock.withLock { self.connected.map(\.microphone) } }, current: { self.find(self.lock.withLock { self.standard }) },
            find: { self.find($0) }, id: { number in self.lock.withLock { self.connected.first { $0.number == number }?.microphone.id } },
            isConnected: { number in self.lock.withLock { self.connected.contains { $0.number == number } } },
            watch: { queue, onChange in
                let id = UUID()
                self.lock.withLock { self.watchers[id] = { queue.async(execute: onChange) } }
                return AnyCancellable { self.lock.withLock { self.watchers[id] = nil } }
            }
        )
    }
}

/// Stands for the audio engine. It hears what a test gives it.
final class MadeUpSource: SoundSource, @unchecked Sendable {
    struct Refusal: Error {}

    /// What the test wants of the sources that are made, and those that were.
    final class Shop: @unchecked Sendable {
        private let lock = NSLock()
        private var made: [MadeUpSource] = []
        /// As many calls of `use` fail.
        var refusals = 0
        /// The hardware has no format yet, as many times.
        var formatless = 0
        /// As many that were asked for a microphone start, and stop by themselves a moment later.
        var quitters = 0
        var sources: [MadeUpSource] { lock.withLock { made } }

        func make() -> any SoundSource {
            lock.withLock {
                let source = MadeUpSource(isRefusing: refusals > 0, isFormatless: formatless > 0, isQuitter: quitters > 0)
                (refusals, formatless, quitters) = (max(refusals - 1, 0), max(formatless - 1, 0), max(quitters - 1, 0))
                made += [source]
                return source
            }
        }
    }

    static let hardware = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    static let node = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    private let isRefusing: Bool, isFormatless: Bool, isQuitter: Bool
    private let lock = NSLock()
    private var steps: [String] = []
    private var onSound: AVAudioNodeTapBlock?
    private var isOn = false, isAskedFor = false
    private var onChange: (@Sendable () -> Void)?

    init(isRefusing: Bool, isFormatless: Bool, isQuitter: Bool) {
        (self.isRefusing, self.isFormatless, self.isQuitter) = (isRefusing, isFormatless, isQuitter)
    }

    /// What was asked of it, in order.
    var log: [String] { lock.withLock { steps } }
    var isRunning: Bool { lock.withLock { isOn } }
    private func note(_ step: String) { lock.withLock { steps += [step] } }

    var formats: (hardware: AVAudioFormat, node: AVAudioFormat) {
        note("formats")
        return (isFormatless ? AVAudioFormat() : Self.hardware, Self.node)
    }

    func use(_ device: AudioDeviceID) throws {
        note("use \(device)")
        if isRefusing { throw Refusal() }
        lock.withLock { isAskedFor = true }
    }

    func watch(_ onChange: @escaping @Sendable () -> Void) -> AnyCancellable {
        lock.withLock { self.onChange = onChange }
        return AnyCancellable { [weak self] in self?.lock.withLock { self?.onChange = nil } }
    }

    func tap(frames: AVAudioFrameCount, format: AVAudioFormat?, onSound: @escaping AVAudioNodeTapBlock) {
        note("tap \(format.map { "\(Int($0.sampleRate))" } ?? "as it is")")
        lock.withLock { self.onSound = onSound }
    }

    func start() throws {
        note("start")
        let quits = lock.withLock {
            isOn = true
            return isQuitter && isAskedFor
        }
        if quits { DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) { self.quit() } }
    }

    /// As an audio engine does when its microphone gets another format.
    func quit() {
        lock.withLock {
            isOn = false
            return onChange
        }?()
    }

    func stop() {
        note("stop")
        lock.withLock { (isOn, onSound) = (false, nil) }
    }

    /// A tenth of a second of a tone.
    func hear() {
        let buffer = AVAudioPCMBuffer(pcmFormat: Self.hardware, frameCapacity: 4_800)!
        buffer.frameLength = 4_800
        for frame in 0 ..< 4_800 { buffer.floatChannelData![0][frame] = sin(Float(frame) / 10) / 4 }
        lock.withLock { onSound }?(buffer, AVAudioTime(hostTime: mach_absolute_time()))
    }
}
