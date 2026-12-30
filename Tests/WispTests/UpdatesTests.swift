import XCTest
@testable import Wisp

@MainActor
final class UpdatesTests: XCTestCase {
    private func looked(_ own: String, _ reply: String, isOn: Bool = true) async throws -> String? {
        let name = "updates-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(isOn, forKey: Switch.updates.rawValue)
        let updates = Updates(own: own) { if reply.isEmpty { throw URLError(.notConnectedToInternet) } else { return Data(reply.utf8) } }
        await updates.look(in: defaults)
        return updates.newer?.description
    }

    func testSaysOnlyWhatIsNewer() async throws {
        let latest = #"{"tag_name":"v0.10.0"}"#
        let (old, same, newer) = (try await looked("0.9.1", latest), try await looked("0.10.0", latest), try await looked("0.11.0", latest))
        XCTAssertEqual([old, same, newer], ["0.10.0", nil, nil])
        let (off, offline) = (try await looked("0.9.1", latest, isOn: false), try await looked("0.9.1", ""))
        XCTAssertEqual([off, offline], [nil, nil])
    }
}
