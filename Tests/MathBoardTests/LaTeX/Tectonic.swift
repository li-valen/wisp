import Foundation
import XCTest

/// Sets LaTeX with what is on this Mac already. `--only-cached` keeps it off the network.
enum Tectonic {
    struct Outcome {
        /// Empty when only the setting was asked for.
        let pdf: Data
        /// The signs that would be missing on paper, and the commands that do not belong into math.
        let log: String
    }

    struct Failed: Error, CustomStringConvertible { let description: String }

    private static let places = ["/opt/homebrew/bin/tectonic", "/usr/local/bin/tectonic"]

    /// A document that loads nothing but amsmath and amssymb. At 12 points, because the bold letters of 10 are not in the cache
    /// that a usual installation starts with.
    static func document(_ body: String, page: String = "") -> String {
        #"""
        \documentclass[12pt]{article}
        \usepackage{amsmath,amssymb}
        \#(page)
        \begin{document}
        \#(body)
        \end{document}
        """#
    }

    /// Without a PDF, TeX needs the measures of a font and not its shapes. More fonts are in the cache in that way.
    static func set(_ document: String, asPDF: Bool = true) throws -> Outcome {
        guard let command = places.first(where: FileManager.default.isExecutableFile) else { throw XCTSkip("tectonic is not installed") }
        let folder = FileManager.default.temporaryDirectory.appending(path: "wisp-latex-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (process, output) = (Process(), Pipe())
        try Data(document.utf8).write(to: folder.appending(path: "page.tex"))
        process.executableURL = URL(filePath: command)
        process.arguments = ["--only-cached", "--keep-logs", "--outfmt", asPDF ? "pdf" : "xdv", "page.tex"]
        process.currentDirectoryURL = folder
        (process.standardOutput, process.standardError) = (output, output)
        try process.run()
        let said = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failed(description: String(decoding: said, as: UTF8.self)) }
        let log = try String(decoding: Data(contentsOf: folder.appending(path: "page.log")), as: UTF8.self)
        let lines = log.split(separator: "\n").filter { $0.contains("Missing character") || $0.contains("invalid in math mode") }
        return Outcome(pdf: asPDF ? try Data(contentsOf: folder.appending(path: "page.pdf")) : Data(), log: lines.joined(separator: "\n"))
    }
}
