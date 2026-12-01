import Foundation

/// The real apps of this Mac: apps that are not a part of the Deck. An application file names one by its name.
public enum RealApps {
    /// The folders where macOS keeps apps, in the order in which a name is looked for.
    public static let folders: [URL] = [
        URL(fileURLWithPath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        URL(fileURLWithPath: "/System/Applications"),
        URL(fileURLWithPath: "/System/Applications/Utilities"),
        URL(fileURLWithPath: "/Applications/Utilities"),
    ]

    /// The app with this name, as `open -a` takes it: "Safari", "safari" or "Safari.app". The first folder wins.
    /// A name that is a path is no app: the name comes from a file, and it must not point out of the app folders.
    // ponytail: the standard folders only. An app in a different folder is not found; ask Launch Services when one is needed.
    public static func url(named name: String, in folders: [URL] = folders) -> URL? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.contains("/") else { return nil }
        let wanted = (name.lowercased().hasSuffix(".app") ? name : name + ".app").lowercased()
        for folder in folders {
            let entries = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            if let app = entries.first(where: { $0.lastPathComponent.lowercased() == wanted }) { return app }
        }
        return nil
    }

    /// The bundle ID of the app with this name. Nil when no such app is there.
    public static func bundleID(named name: String, in folders: [URL] = folders) -> String? {
        url(named: name, in: folders).flatMap { Bundle(url: $0)?.bundleIdentifier }
    }
}
