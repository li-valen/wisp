// The names come from Freefall's instant.py (MIT, see THIRD_PARTY.md).
import Foundation

/// Which apps are web browsers, by the name that macOS shows.
public enum BrowserNames {
    private static let names: Set<String> = [
        "arc", "orion", "zen", "zen browser", "duckduckgo", "librewolf", "tor browser", "mullvad browser", "waterfox", "floorp", "vivaldi", "sigmaos",
        "dia", "comet", "thorium", "yandex", "whale", "naver whale",
    ]
    /// These have channels and editions, such as "Google Chrome Canary" and "Safari Technology Preview".
    private static let families = ["google chrome", "chromium", "microsoft edge", "firefox", "safari", "brave", "brave browser", "opera"]

    public static func contains(_ app: String) -> Bool {
        let name = app.trimmingCharacters(in: .whitespaces).lowercased()
        return names.contains(name) || families.contains { name == $0 || name.hasPrefix($0 + " ") }
    }
}
