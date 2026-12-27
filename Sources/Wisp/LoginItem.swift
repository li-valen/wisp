import Combine
import ServiceManagement

/// What macOS knows about opening Wisp at login. Tests put a made-up Mac here.
@MainActor
struct LoginService {
    enum State { case off, on, needsApproval }

    let state: () -> State
    let register: () throws -> Void
    let unregister: () throws -> Void
    let openSettings: () -> Void

    /// Only `Senses.live` has this one.
    static let mac = LoginService(
        state: {
            switch SMAppService.mainApp.status {
            case .enabled: .on
            case .requiresApproval: .needsApproval
            // Some versions of macOS do not find an app that was never registered. It can be registered all the same.
            case .notRegistered, .notFound: .off
            @unknown default: .off
            }
        },
        register: { try SMAppService.mainApp.register() },
        unregister: { try SMAppService.mainApp.unregister() },
        openSettings: { SMAppService.openSystemSettingsLoginItems() }
    )

    /// Remembers it, and tells nobody.
    static func madeUp() -> LoginService {
        final class Memory { var state = State.off }
        let memory = Memory()
        return LoginService(state: { memory.state }, register: { memory.state = .on }, unregister: { memory.state = .off }, openSettings: {})
    }
}

/// "Open at login". Off until somebody turns it on. macOS keeps it, and the person can change it there, so Wisp remembers nothing and
/// reads it each time.
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var state = LoginService.State.off
    /// Why the last click changed nothing.
    @Published private(set) var problem: String?

    private let service: LoginService

    init(_ service: LoginService? = nil) { self.service = service ?? .madeUp() }

    /// The person wants it, whether macOS has let them so far or not.
    var isOn: Bool { state != .off }

    /// What is left to do in System Settings.
    var note: String? { problem ?? (state == .needsApproval ? "macOS waits for you to allow it." : nil) }

    func refresh() {
        problem = nil
        state = service.state()
    }

    func turn(on isWanted: Bool) {
        refresh()
        guard isWanted != isOn else { return }
        var isRefused = false
        do { if isWanted { try service.register() } else { try service.unregister() } } catch { isRefused = true }
        state = service.state()
        // macOS also refuses when it only waits for a yes. Wisp is in its list then, and `note` says what is left to do.
        guard isRefused, isWanted != isOn else { return }
        problem = isWanted ? "macOS did not take it. Add Wisp yourself." : "macOS did not let go of it. Remove Wisp yourself."
    }

    func openSettings() { service.openSettings() }
}
