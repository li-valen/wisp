import AVFoundation
import Combine
import CoreAudio

/// What records for `MicrophoneFeed`: the audio engine, or a stand-in, so that no test ever opens a microphone. How another microphone than
/// that of macOS is used is adapted from Freefall, see THIRD_PARTY.md.
protocol SoundSource: AnyObject {
    var isRunning: Bool { get }
    /// What comes in and what is handed on. They can differ after `use(_:)`.
    var formats: (hardware: AVAudioFormat, node: AVAudioFormat) { get }
    /// Listens with this microphone instead of the one that macOS uses. Call it first, because the formats go by it.
    func use(_ device: AudioDeviceID) throws
    /// Tells when the microphone or its format has changed, on any thread.
    func watch(_ onChange: @escaping @Sendable () -> Void) -> AnyCancellable
    /// - Parameter format: Nil for the one that is handed on. With another one than the hardware's this raises an exception that Swift
    ///   cannot catch.
    func tap(frames: AVAudioFrameCount, format: AVAudioFormat?, onSound: @escaping AVAudioNodeTapBlock)
    func start() throws
    func stop()
}

/// The microphone is only turned on by `start()`.
final class EngineSource: SoundSource {
    private let engine = AVAudioEngine()

    var isRunning: Bool { engine.isRunning }
    var formats: (hardware: AVAudioFormat, node: AVAudioFormat) {
        (engine.inputNode.inputFormat(forBus: 0), engine.inputNode.outputFormat(forBus: 0))
    }

    func use(_ device: AudioDeviceID) throws {
        var device = device
        let status = engine.inputNode.audioUnit.map {
            AudioUnitSetProperty(
                $0, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, UInt32(MemoryLayout<AudioDeviceID>.size)
            )
        }
        guard status == noErr else { throw DictationError.audio("it could not be chosen.") }
    }

    func watch(_ onChange: @escaping @Sendable () -> Void) -> AnyCancellable {
        NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange, object: engine).sink { _ in onChange() }
    }

    func tap(frames: AVAudioFrameCount, format: AVAudioFormat?, onSound: @escaping AVAudioNodeTapBlock) {
        engine.inputNode.installTap(onBus: 0, bufferSize: frames, format: format, block: onSound)
        engine.prepare()
    }

    func start() throws { try engine.start() }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }
}
