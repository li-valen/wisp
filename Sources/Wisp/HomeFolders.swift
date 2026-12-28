import Foundation
import WispHandsCore

/// The person's own folders, for "open my Projects folder".
enum HomeFolders {
    /// macOS asks about none of these, as it would about what is in Documents.
    private static let places = ["~", "~/Developer", "~/Projects", "~/Code"]

    static func all() -> [OpenNames.Folder] { places.flatMap(folders) }

    static func folders(in place: String) -> [OpenNames.Folder] {
        let url = URL(filePath: (place as NSString).expandingTildeInPath, directoryHint: .isDirectory)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey]
        // A place that is not there has none.
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return items.compactMap { item in
            guard let kind = try? item.resourceValues(forKeys: keys), kind.isDirectory == true, kind.isPackage != true else { return nil }
            return OpenNames.Folder(name: item.lastPathComponent, path: place + "/" + item.lastPathComponent)
        }
    }
}
