import Foundation
import os
import ReflexCore

/// Starts the engines that the person has installed, and gets one of the catalogue with Homebrew once they have said yes to it. Nothing is ever fetched without that click.
public final class EngineShop: EngineOpening, @unchecked Sendable {  // `asked` is guarded by `lock`
    /// Asks the person. The answer may take as long as it takes: the game goes on meanwhile.
    public typealias Ask = @Sendable (EngineInfo) async -> Bool

    private static let log = Logger(subsystem: "com.valen.wisp", category: "engine")
    static let brews = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
    /// A path that the person has set: `defaults write com.valen.wisp engine.stockfish /path/to/it`.
    static let pathKey = "engine.", declinedKey = "engines.declined"
    private static let longest = 900.0

    private let folders: [String]?, brews: [String], defaults: UserDefaults, ask: Ask
    private let lock = NSLock()
    private var asked: Set<String> = []

    public convenience init(defaults: UserDefaults = .standard, ask: @escaping Ask) { self.init(folders: nil, brews: Self.brews, defaults: defaults, ask: ask) }

    init(folders: [String]?, brews: [String], defaults: UserDefaults, ask: @escaping Ask) {
        (self.folders, self.brews, self.defaults, self.ask) = (folders, brews, defaults, ask)
    }

    private func program(_ engine: EngineInfo) -> URL? { EngineCatalog.path(of: engine, own: defaults.string(forKey: Self.pathKey + engine.id), in: folders) }

    /// Those that are on this Mac.
    public var installed: [String] { EngineCatalog.all.filter { program($0) != nil }.map(\.id) }

    public func open(_ name: String) -> (any GameEngine)? { EngineCatalog.engine(name).flatMap(program).flatMap(UCIEngine.init) }

    public func offer(_ name: String) {
        guard let engine = EngineCatalog.engine(name), program(engine) == nil, let brew = brews.first(where: FileManager.default.isExecutableFile) else { return }
        let declined = defaults.stringArray(forKey: Self.declinedKey) ?? []
        guard !declined.contains(engine.id), lock.withLock({ asked.insert(engine.id).inserted }) else { return }
        Task.detached(priority: .utility) { [self] in
            guard await ask(engine) else { return defaults.set(declined + [engine.id], forKey: Self.declinedKey) }
            await Self.install(engine, with: URL(fileURLWithPath: brew))
        }
    }

    /// Homebrew checks what it gets by itself. The formula is the one of the catalogue, and never a word from anywhere else.
    private static func install(_ engine: EngineInfo, with brew: URL) async {
        let process = Process()
        (process.executableURL, process.arguments) = (brew, ["install", "--formula", engine.id])
        process.environment = [
            "HOME": NSHomeDirectory(), "PATH": brew.deletingLastPathComponent().path + ":/usr/bin:/bin:/usr/sbin:/sbin", "HOMEBREW_NO_ANALYTICS": "1", "HOMEBREW_NO_ENV_HINTS": "1",
            "HOMEBREW_NO_INSTALL_UPGRADE": "1", "NONINTERACTIVE": "1",
        ]
        (process.standardInput, process.standardOutput, process.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        process.qualityOfService = .utility
        do { try process.run() } catch { return log.error("Homebrew did not start: \((error as NSError).code)") }
        let limit = Date(timeIntervalSinceNow: longest)
        while process.isRunning, Date() < limit { do { try await Task.sleep(for: .milliseconds(200)) } catch { break } }
        if process.isRunning { process.terminate() } else { log.notice("Homebrew has ended with \(process.terminationStatus)") }
    }
}
