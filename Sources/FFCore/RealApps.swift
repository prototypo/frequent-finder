import CoreGraphics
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

/// Where the window of a real app goes on the Deck's screen.
public enum WindowPlace {
    /// The height of the Deck's own line above the real window, in points: the project's name, the app's name, the moves.
    public static let header: CGFloat = 72

    /// The frame of the real window for the Accessibility API, which counts y down from the top of the first screen.
    /// `screen` is the Deck's screen as AppKit gives it, with y up from the bottom of the first screen.
    /// `primaryHeight` is the height of the first screen.
    /// The card is 86% of the screen's width and 80% of its height, in the middle, as the Deck's other app cards.
    /// The window is the card with the header taken from its top.
    public static func window(onScreen screen: CGRect, primaryHeight: CGFloat) -> CGRect {
        let top = primaryHeight - screen.maxY
        return CGRect(x: (screen.minX + screen.width * 0.07).rounded(), y: (top + screen.height * 0.1 + header).rounded(),
                      width: (screen.width * 0.86).rounded(), height: (screen.height * 0.8 - header).rounded())
    }
}
