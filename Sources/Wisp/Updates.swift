import AppKit
import os
import WispCore

/// Looks once a day whether there is a newer Wisp, and says so in the panel. It never fetches or installs one: the button opens the page to download it.
@MainActor
final class Updates: ObservableObject {
    typealias Fetch = @Sendable () async throws -> Data

    /// The version that is newer than this one.
    @Published private(set) var newer: ReleaseNumber?

    private static let page = "https://github.com/li-valen/wisp/releases/latest", question = "https://api.github.com/repos/li-valen/wisp/releases/latest"
    private static let day: Duration = .seconds(24 * 60 * 60), first: Duration = .seconds(20)
    private static let log = Logger(subsystem: "com.valen.wisp", category: "updates")

    private let own: ReleaseNumber?, fetch: Fetch?
    private var work: Task<Void, Never>?

    /// Without a way to ask it never does, so that no test uses the network.
    init(own: String? = nil, fetch: Fetch? = nil) { (self.own, self.fetch) = (own.flatMap(ReleaseNumber.init), fetch) }

    static var live: Updates { Updates(own: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) { try await ask() } }

    /// From the start of Wisp on, as long as the switch is on.
    func begin(in defaults: UserDefaults) {
        guard fetch != nil, work == nil else { return }
        work = Task { [weak self] in
            var pause = Self.first
            while !Task.isCancelled {
                do { try await Task.sleep(for: pause) } catch { return }
                await self?.look(in: defaults)
                pause = Self.day
            }
        }
    }

    func look(in defaults: UserDefaults) async {
        guard Switch.updates.isOn(in: defaults) else { return newer = nil }
        guard let fetch, let own else { return }
        do {
            guard let latest = ReleaseNumber(reply: try await fetch()) else { return }
            newer = latest > own ? latest : nil
        } catch {
            // Tomorrow is soon enough. Nobody has to know that they were offline.
            Self.log.info("No answer about new versions: \((error as NSError).code)")
        }
    }

    func openPage() { if let page = URL(string: Self.page) { NSWorkspace.shared.open(page) } }

    /// Says nothing about the person or the Mac: no name, no number, and not even which version asks.
    private static func ask() async throws -> Data {
        guard let url = URL(string: question) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Wisp", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession(configuration: ClaudeClient.configuration()).data(for: request, delegate: RedirectBlocker())
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 1_000_000 else { throw URLError(.badServerResponse) }
        return data
    }
}
