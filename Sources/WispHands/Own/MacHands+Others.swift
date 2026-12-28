import AppKit
import WispHandsCore

extension MacHands {
    public func others(reachedBy command: HandCommand, at aim: Aim) async -> [FrontApp]? {
        do {
            guard try await probe.answer(probe.desktop.sight) == .inFront else { return [] }
            let places = [aim.point, aim.end].compactMap { $0 }
            guard let there = places.isEmpty ? [] : probe.desktop.apps(at: places) else { return nil }
            guard command.goesToTheFocus, let typedInto = try await probe.answer(probe.desktop.appWithKeys) else { return there }
            return there + [typedInto]
        } catch {
            return nil  // and whoever asked does not go on
        }
    }
}

private extension HandCommand {
    /// Whether it goes to whatever has the keyboard already.
    var goesToTheFocus: Bool {
        switch self {
        case .key, .type(_, nil): true
        case .click, .type, .scroll, .drag, .menu, .open, .focus, .wait, .done: false
        }
    }
}

extension MacDesktop {
    public func apps(at places: [CGPoint]) -> [FrontApp]? {
        let windows = WindowOrder.windows(), screens = screens()
        guard !windows.isEmpty else { return nil }
        return Set(places.flatMap { WindowOrder.apps(at: $0, in: windows, screens: screens, without: getpid()) }).map(Self.named)
    }

    public func appWithKeys() throws -> FrontApp? { try Self.appWithKeyboard().map { Self.named(try $0.pid()) } }

    /// Helpers of macOS are no apps, and only known by their number.
    private static func named(_ process: pid_t) -> FrontApp {
        NSRunningApplication(processIdentifier: process).map(named) ?? FrontApp(name: "", bundleID: "", pid: process)
    }
}
