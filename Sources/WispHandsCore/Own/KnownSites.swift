// The idea of a fixed list and its first entries come from Freefall's open_sites.py (MIT, see THIRD_PARTY.md).

import Foundation

/// Sites that people call by a name, for "open YouTube". Only these: no address is ever made up from a name.
public enum KnownSites {
    public struct Site: Equatable, Sendable {
        public let name: String
        public let address: String
        /// The letters of what it is called, without blanks: "you tube" is heard as well.
        let keys: [String]
    }

    public static let all: [Site] = [
        site("YouTube", "youtube.com"), site("GitHub", "github.com"), site("Google", "google.com"), site("Gmail", "mail.google.com", "googlemail"),
        site("Google Drive", "drive.google.com"), site("Google Docs", "docs.google.com"), site("Google Sheets", "sheets.google.com"),
        site("Google Slides", "slides.google.com"), site("Google Calendar", "calendar.google.com"), site("Google Maps", "maps.google.com"),
        site("Google Translate", "translate.google.com"), site("Google Scholar", "scholar.google.com"), site("Wikipedia", "wikipedia.org"),
        site("Reddit", "reddit.com"), site("LinkedIn", "linkedin.com"), site("Twitter", "x.com"), site("Instagram", "instagram.com"), site("Facebook", "facebook.com"),
        site("Netflix", "netflix.com"), site("Amazon", "amazon.com"), site("Hacker News", "news.ycombinator.com"), site("Stack Overflow", "stackoverflow.com"),
        site("arXiv", "arxiv.org"), site("Overleaf", "overleaf.com"), site("Wolfram Alpha", "wolframalpha.com"), site("Desmos", "desmos.com"),
        site("ChatGPT", "chatgpt.com"), site("Claude", "claude.ai"), site("Notion", "notion.so"), site("Figma", "figma.com"), site("Spotify", "open.spotify.com"),
        site("WhatsApp", "web.whatsapp.com"), site("Twitch", "twitch.tv"),
    ]

    /// The hosts of those that are called by their name there, each as whole words: "Google Docs" is not Google.
    static func hosts(namedIn text: String) -> [String] {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.indices.compactMap { start in
            (1...3).reversed().lazy.compactMap { count in
                guard start + count <= words.count else { return nil }
                let key = words[start..<start + count].joined()
                return all.first { $0.keys.contains(key) }.flatMap { URL(string: $0.address)?.host() }
            }.first
        }
    }

    private static func site(_ name: String, _ host: String, _ others: String...) -> Site {
        Site(name: name, address: "https://" + host, keys: [name.lowercased().filter { $0 != " " }] + others)
    }
}
