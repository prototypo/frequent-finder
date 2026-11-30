import Foundation

public enum TerminalApp: String, Codable, CaseIterable, Sendable {
    case terminal, iterm

    public var bundleID: String {
        switch self {
        case .terminal: "com.apple.Terminal"
        case .iterm: "com.googlecode.iterm2"
        }
    }

    public var displayName: String {
        switch self {
        case .terminal: "Terminal"
        case .iterm: "iTerm"
        }
    }
}

public struct ProjectURL: Codable, Hashable, Sendable {
    public var url: String
    public var label: String?

    public init(url: String, label: String? = nil) {
        self.url = url
        self.label = label
    }

    /// Text to show: the label, or the URL when there is no label.
    public var title: String { label ?? url }
}

public struct Project: Codable, Hashable, Sendable {
    /// Fixed for the life of the project, so other tools can refer to it after a rename.
    public let id: UUID
    public var name: String
    /// Absolute path of the project's top-level folder. Nil for a project that is only a set of
    /// repos, files and links; then every item is stored as an absolute path.
    public var path: String?
    /// Files and folders: relative to `path` when inside the project, else absolute.
    public var keyFiles: [String]
    public var urls: [ProjectURL]
    /// Git repositories shown with their own status. Stored like `keyFiles`.
    public var repos: [String]
    /// Inactive projects are hidden from the menu and the All Projects window.
    public var active: Bool
    /// Free-form text notes. Nil when there are none.
    public var notes: String?

    public init(id: UUID = UUID(), name: String, path: String?, keyFiles: [String] = [], urls: [ProjectURL] = [], repos: [String] = [],
                active: Bool = true, notes: String? = nil) {
        self.id = id
        self.name = name
        self.path = path
        self.keyFiles = keyFiles
        self.urls = urls
        self.repos = repos
        self.active = active
        self.notes = notes
    }

    /// The full path of a stored key file or repo.
    public func fullPath(of keyFile: String) -> String {
        guard let path, !keyFile.hasPrefix("/") else { return keyFile }
        return (path as NSString).appendingPathComponent(keyFile)
    }

    /// Short text for a key file or repo: the stored path inside the project, `(external)/<name>`
    /// outside it, or just `<name>` when the project has no folder.
    public func displayName(of keyFile: String) -> String {
        guard keyFile.hasPrefix("/") else { return keyFile }
        let last = (keyFile as NSString).lastPathComponent
        return path == nil ? last : "(external)/" + last
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        path = try c.decodeIfPresent(String.self, forKey: .path)
        keyFiles = try c.decodeIfPresent([String].self, forKey: .keyFiles) ?? []
        urls = try c.decodeIfPresent([ProjectURL].self, forKey: .urls) ?? []
        repos = try c.decodeIfPresent([String].self, forKey: .repos) ?? []
        active = try c.decodeIfPresent(Bool.self, forKey: .active) ?? true
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
    }
}

/// The project list with the terminal app: what `ff`, `pmt` and the apps work with. It is read from the owner's
/// notes and written back to them; see `ConfigStore`. The old list file, `projects.json`, has the same shape.
public struct Config: Codable, Equatable, Sendable {
    public var terminal: TerminalApp
    public var projects: [Project]

    public init(terminal: TerminalApp = .terminal, projects: [Project] = []) {
        self.terminal = terminal
        self.projects = projects
    }

    enum CodingKeys: String, CodingKey { case terminal, projects }

    /// An old list file can have more in it: linked apps, and stamps of a sync. They are not read.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        terminal = try c.decodeIfPresent(TerminalApp.self, forKey: .terminal) ?? .terminal
        projects = try c.decodeIfPresent([Project].self, forKey: .projects) ?? []
    }

    /// The project id in a `<scheme>://project/<UUID>` link; nil for anything else.
    public static func projectID(in url: URL, scheme: String) -> UUID? {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme?.caseInsensitiveCompare(scheme) == .orderedSame, c.host == "project"
        else { return nil }
        let parts = c.path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].isEmpty else { return nil }
        return UUID(uuidString: String(parts[1]))
    }

    /// The config as pretty-printed JSON, exactly as saved to disk.
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

/// Reads and writes the project list.
///
/// The list is the notes in `Projects/` of the owner's vault: `init(vaults:mayWriteOwner:)`. A load reads the notes.
/// A save makes the notes follow the change, with small edits, so all other text in a note stays.
///
/// Before that, the list was one file, `projects.json`. `init(url:)` still reads and writes such a file: for the
/// first setup of the vaults on a Mac that has an old list, and for tests of the commands that change a list.
public struct ConfigStore: Sendable {
    /// The old list file. Used only when `vaults` is nil.
    public let url: URL
    /// The vaults that hold the project notes. Nil for a store on a list file.
    public let vaults: Vaults?
    /// True for the owner at a terminal and for the owner's apps: only they change the owner's notes.
    public let mayWriteOwner: Bool

    /// A store on a list file.
    public init(url: URL = ConfigStore.defaultURL) {
        self.url = url
        vaults = nil
        mayWriteOwner = true
    }

    /// The store on the owner's project notes.
    public init(vaults: Vaults, mayWriteOwner: Bool) {
        url = ConfigStore.defaultURL
        self.vaults = vaults
        self.mayWriteOwner = mayWriteOwner
    }

    /// The old list file: `$FF_CONFIG` if set, else `~/.config/frequent-finder/projects.json`.
    public static var defaultURL: URL {
        if let path = ProcessInfo.processInfo.environment["FF_CONFIG"] {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/frequent-finder/projects.json")
    }

    /// The name the old list file gets when the notes take its place. It stays as a copy of what the list was.
    public static var retiredURL: URL { defaultURL.deletingLastPathComponent().appendingPathComponent("projects-moved-to-the-vault.json") }

    /// Takes the old list file out of use, one time: it gets the name `retiredURL`. From then on nothing reads it.
    /// Before that the terminal app in it goes to the Deck's own settings, when they have none.
    /// It does nothing when there is no old file, when the notes are not there to take its place, or when a file
    /// with the new name is there already. An app of the owner's calls this at its start.
    public static func retireOldList(vaults: Vaults) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: defaultURL.path), !fm.fileExists(atPath: retiredURL.path),
              fm.fileExists(atPath: vaults.human.appendingPathComponent("Projects").path) else { return }
        if Vaults.setting("terminal") == nil, Vaults.chosenFolder() != nil, let old = try? ConfigStore().load() {
            try? Vaults.set("terminal", to: old.terminal.rawValue)
        }
        try? fm.moveItem(at: defaultURL, to: retiredURL)
    }

    /// The list. From the notes: a note that cannot be read is left out. From a file: a missing file is an empty
    /// list, and a file that cannot be parsed throws `FFError.badConfig`.
    public func load() throws -> Config {
        if let vaults { return Config(terminal: Vaults.terminal(config: nil), projects: vaults.projects()) }
        guard FileManager.default.fileExists(atPath: url.path) else { return Config() }
        do {
            return try JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
        } catch {
            throw FFError.badConfig("\(url.path): \(error.localizedDescription)")
        }
    }

    /// Writes a list file atomically: a temp file in the same folder replaces the original.
    public func save(_ config: Config) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try config.jsonData().write(to: url, options: .atomic)
    }

    /// Saves the change from `before` to `config`. On the notes: each changed project's note gets the same change,
    /// and a new terminal app goes to the Deck's settings. Throws `ownerOnly` when a note must change and this
    /// store may not write the owner's notes. On a list file: the file is written.
    public func save(_ config: Config, changedFrom before: Config) throws {
        guard let vaults else { return try save(config) }
        try vaults.apply(from: before.projects, to: config.projects, mayWriteOwner: mayWriteOwner)
        if config.terminal != before.terminal { try Vaults.set("terminal", to: config.terminal.rawValue) }
    }

    /// Reads the list again, applies `change`, and saves if anything changed. Reading first means that edits
    /// made by others since the last read are kept, and a broken list file is never overwritten.
    @discardableResult
    public func update(_ change: (inout Config) throws -> Void) throws -> Config {
        var config = try load()
        let before = config
        try change(&config)
        if config != before { try save(config, changedFrom: before) }
        // From the notes, what was saved is what the notes now say: a link is written in its safe form, for example.
        return vaults == nil ? config : try load()
    }
}
