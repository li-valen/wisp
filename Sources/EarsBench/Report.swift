import Foundation

/// Tables for the terminal.
enum Report {
    static func errors(_ lines: [ErrorTrial.Line], hearings: [String], conditions: [Condition]) {
        for condition in conditions {
            print("\n## \(condition.rawValue)")
            print(row(["", "words wrong", "sentences right", "commands right", "names missed", "words invented", "time"]))
            for hearing in hearings {
                let mine = lines.filter { $0.hearing == hearing && $0.condition == condition }
                let words = mine.map(\.score.words).reduce(0, +), errors = mine.map(\.score.errors).reduce(0, +)
                let commands = mine.filter { $0.recording.sentence.isCommand }
                let names = mine.map(\.score.names).reduce(0, +), missed = mine.flatMap(\.score.missedNames).count
                print(row([
                    hearing, "\(errors) of \(words) (\(percent(errors, words)))", "\(mine.filter(\.score.isRight).count) of \(mine.count)",
                    "\(commands.filter(\.score.isRight).count) of \(commands.count)", "\(missed) of \(names)", "\(mine.flatMap(\.score.invented).count)",
                    milliseconds(median(mine.map(\.wait))),
                ]))
            }
        }
        for line in lines where !line.score.isRight || !line.score.invented.isEmpty {
            print("\(line.condition.rawValue) \(line.recording.sentence.id)-\(line.recording.voice) \(line.hearing): \"\(line.final)\" for \"\(line.recording.sentence.written)\"")
        }
    }

    static func row(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
    static func percent(_ part: Int, _ whole: Int) -> String { whole == 0 ? "-" : String(format: "%.1f %%", 100 * Double(part) / Double(whole)) }
    static func milliseconds(_ seconds: Double) -> String { String(format: "%.0f ms", seconds * 1000) }
    static func median(_ values: [Double]) -> Double { share(values, 0.5) }
    static func share(_ values: [Double], _ part: Double) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[min(Int(Double(sorted.count) * part), sorted.count - 1)]
    }
}
