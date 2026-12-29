import Foundation

// Arena <folder of the pages> <page?query> <log.json>. Then on standard input: "look <picture> <list>" for a new picture and the list of controls, "do <a line
// as Claude writes it>", "steps", and "end". It says "ready", "looked", what came of the last step and, after "end", "over".
setvbuf(stdout, nil, _IOLBF, 0)
URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0)

struct Report: Encodable {
    let page: String, steps: [Play.Step], presses: [ChromeInput.Press], pictures: Int, lateMedian: Double, lateWorst: Double, result: String
}

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    print("Arena <folder of the pages> <page?query> <log.json>")
    exit(2)
}
let pages = URL(fileURLWithPath: arguments[1]), log = URL(fileURLWithPath: arguments[3])
let chrome = try Chrome(in: log.deletingLastPathComponent())
let play = Play(chrome, script: try String(contentsOf: pages.appending(path: "controls.js"), encoding: .utf8))
chrome.open(pages.absoluteString + "/" + arguments[2])
play.eyes.start()
print("ready")
reading: while let line = readLine() {
    let words = line.split(separator: " ", maxSplits: 1).map(String.init)
    switch words.first {
    case "look":
        let files = words[1].split(separator: " ").map { URL(fileURLWithPath: String($0)) }
        try play.look(files[0], files[1])
        print("looked")
    case "do": play.carryOut(words[1])
    case "steps": print("steps", play.steps.last.map { "\($0.end) | \($0.note)" } ?? "none", chrome.value("R.done === true") ?? "?")
    default: break reading
    }
}
Thread.sleep(forTimeInterval: 0.35)
try chrome.picture()?.write(to: log.deletingPathExtension().appendingPathExtension("end.jpg"))
let late = play.eyes.delays.sorted()
let report = Report(
    page: arguments[2], steps: play.steps, presses: play.input.presses, pictures: late.count,
    lateMedian: late.isEmpty ? 0 : late[late.count / 2], lateWorst: late.last ?? 0, result: chrome.value("R") ?? "null"
)
try JSONEncoder().encode(report).write(to: log)
chrome.close()
print("over")
