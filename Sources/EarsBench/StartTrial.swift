import CoreML
import Darwin
import Foundation
import WispEars

/// How long the model takes until it can be used, how long each reading takes, and how much memory it holds.
struct StartTrial {
    static let lengths = [0.5, 1, 3, 5, 10, 14.9, 20, 40]
    let folder: URL

    func run(units: MLComputeUnits) async throws {
        // All recordings one after the other, of which each reading takes another stretch.
        let speech = try Recording.all(in: folder, sentences: Sentences.all).flatMap(\.sound)
        print("memory before: \(Memory.megabytes) MB")
        let watch = Stopwatch()
        var parakeet: Parakeet? = try await Parakeet(folder: Places.parakeet, units: units)
        print("loaded after \(Report.milliseconds(watch.seconds)), memory \(Memory.megabytes) MB")
        let first = Stopwatch()
        _ = try await parakeet?.read(Array(speech.prefix(48_000)), in: "en", expecting: [])
        print("first reading: \(Report.milliseconds(first.seconds)), memory \(Memory.megabytes) MB")
        for length in Self.lengths {
            var times: [Double] = []
            let before = clock()
            for turn in 0..<20 {
                let count = Int(length * Recording.sampleRate), start = turn * 200_000 % (speech.count - count)
                let sound = Array(speech[start..<(start + count)])
                let watch = Stopwatch()
                _ = try await parakeet?.read(sound, in: "en", expecting: [])
                times.append(watch.seconds)
            }
            let processor = Double(clock() - before) / Double(CLOCKS_PER_SEC) / Double(times.count)
            print("\(length) s of speech: \(Report.milliseconds(Report.median(times))), slowest \(Report.milliseconds(times.max() ?? 0)), "
                + "processor \(Report.milliseconds(processor))")
        }
        parakeet = nil
        try await Task.sleep(for: .seconds(2))
        print("memory after letting go: \(Memory.megabytes) MB")
        let again = Stopwatch()
        parakeet = try await Parakeet(folder: Places.parakeet, units: units)
        _ = try await parakeet?.read(Array(speech.prefix(48_000)), in: "en", expecting: [])
        print("loaded again and read once after \(Report.milliseconds(again.seconds))")
    }
}

/// What this process costs, as Activity Monitor counts it.
enum Memory {
    static var megabytes: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_000_000) : 0
    }
}
