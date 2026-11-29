import Foundation
import FFCore

public struct BoardsStore: Sendable {
    public let url: URL
    /// Nil means read the device file at save time.
    public let device: Device?

    public init(url: URL = BoardsStore.defaultURL, device: Device? = nil) {
        self.url = url
        self.device = device
    }

    /// `$PMT_CONFIG` if set, else `Kanban/boards.json` in the AI's vault. See `Vaults.standard` for where that is.
    public static var defaultURL: URL {
        if let path = ProcessInfo.processInfo.environment["PMT_CONFIG"] {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return Vaults.standard.claude.appendingPathComponent("Kanban/boards.json")
    }

    /// Where OpenPMTools kept the boards, before they moved to the vault.
    public static var oldURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/openpmtools/boards.json")
    }

    /// The name the old file gets after the move. It stays in its folder as a copy that nothing reads.
    public static let movedName = "boards-moved-to-the-vault.json"

    /// Moves the boards from the old place to the vault, one time. True when it moved them.
    /// It does nothing when `$PMT_CONFIG` names the file, when the vault has boards already, when there is no
    /// old file, or when the vault's folder is not there yet. A file that cannot be read is not moved.
    /// The copy is checked against the old file before the old file gets its new name.
    @discardableResult
    public static func migrate(from old: URL = oldURL, to new: URL = defaultURL,
                               environment: [String: String] = ProcessInfo.processInfo.environment) throws -> Bool {
        let fm = FileManager.default
        guard environment["PMT_CONFIG"] == nil, !fm.fileExists(atPath: new.path), fm.fileExists(atPath: old.path),
              fm.fileExists(atPath: new.deletingLastPathComponent().deletingLastPathComponent().path) else { return false }
        let before = try BoardsStore(url: old).load()
        try fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: old, to: new)
        guard (try? BoardsStore(url: new).load()) == before else {
            try? fm.removeItem(at: new)
            throw PMTError.badConfig("\(new.path): the copy is not the same as \(old.path)")
        }
        // The move is done when the copy is good. A name that is taken leaves the old file as it is.
        try? fm.moveItem(at: old, to: old.deletingLastPathComponent().appendingPathComponent(movedName))
        return true
    }

    /// A missing file is empty. A file that cannot be parsed throws `PMTError.badConfig`.
    public func load() throws -> BoardsFile {
        guard FileManager.default.fileExists(atPath: url.path) else { return BoardsFile() }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(BoardsFile.self, from: try Data(contentsOf: url))
        } catch {
            throw PMTError.badConfig("\(url.path): \(error.localizedDescription)")
        }
    }

    /// Writes atomically. A save of the vault's boards also writes `copyURL`.
    public func save(_ file: BoardsFile) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try file.jsonData()
        try data.write(to: url, options: .atomic)
        if ProcessInfo.processInfo.environment["PMT_CONFIG"] == nil, url == BoardsStore.defaultURL { BoardsStore.writeCopy(data) }
    }

    /// A copy of the vault's boards next to the project list, `kanban-boards-copy.json`. It is for a backup job:
    /// macOS does not let a background job read a vault in Dropbox, but it lets it read this folder. Nothing reads it back.
    public static var copyURL: URL {
        ConfigStore.defaultURL.deletingLastPathComponent().appendingPathComponent("kanban-boards-copy.json")
    }

    /// A copy that cannot be written is not an error: the boards themselves are saved.
    static func writeCopy(_ data: Data, to url: URL = copyURL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Stamps what changed from `before`, then saves. Returns the file as saved.
    @discardableResult
    public func save(_ file: BoardsFile, changedFrom before: BoardsFile) throws -> BoardsFile {
        let d = try device ?? Device.load()
        let out = file.stamped(from: before, by: d, now: Date())
        try save(out)
        return out
    }

    /// Re-reads, applies `change`, prunes own projects, and saves only if something changed.
    @discardableResult
    public func update(ff: FFCore.Config, _ change: (inout BoardsFile) throws -> Void) throws -> BoardsFile {
        var file = try load()
        let before = file
        try change(&file)
        file.pruneOwnProjects(ff: ff)
        if file != before { file = try save(file, changedFrom: before) }
        return file
    }
}
