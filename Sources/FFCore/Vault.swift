import Foundation

/// The two Obsidian vaults behind the Deck app: the owner's, and the AI's.
/// A project is `Projects/<Name>.md` in either vault, or in both.
public struct Vaults: Equatable, Sendable {
    public var human: URL
    public var claude: URL

    public init(human: URL, claude: URL) {
        self.human = human
        self.claude = claude
    }

    /// The two vaults in a folder: `FF Human` and `FF Claude`.
    public init(in folder: URL) {
        self.init(human: folder.appendingPathComponent("FF Human"), claude: folder.appendingPathComponent("FF Claude"))
    }

    /// The folder the vaults were in before the app asked: Dropbox. A Mac that has them there keeps them there.
    public static var firstFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/CloudStorage/Dropbox")
    }

    /// The file that keeps where the vaults are on this Mac: `$FF_DECK_CONFIG` if set, else
    /// `~/.config/frequent-finder/deck.json`. It is not synced: another Mac can have another folder.
    public static var settingsURL: URL {
        if let path = ProcessInfo.processInfo.environment["FF_DECK_CONFIG"], !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/frequent-finder/deck.json")
    }

    /// One value of the Deck's settings file. Nil when it is not there, or the file cannot be read.
    public static func setting(_ key: String, settings: URL = settingsURL) -> String? {
        guard let data = try? Data(contentsOf: settings), let file = try? JSONDecoder().decode([String: String].self, from: data),
              let value = file[key], !value.isEmpty else { return nil }
        return value
    }

    /// Keeps one value in the Deck's settings file, or takes it out with nil. The file's other values stay.
    public static func set(_ key: String, to value: String?, settings: URL = settingsURL) throws {
        var file = (try? Data(contentsOf: settings)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        file[key] = value
        try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(file).write(to: settings, options: .atomic)
    }

    /// The folder the owner chose for the two vaults. Nil when they did not choose yet, or the file cannot be read.
    public static func chosenFolder(settings: URL = settingsURL) -> URL? {
        setting("vaults", settings: settings).map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
    }

    /// Keeps `folder` as the place of the two vaults. A path in the home folder is kept with `~`.
    public static func choose(_ folder: URL, settings: URL = settingsURL) throws {
        try set("vaults", to: VaultSetup.tilde(folder.standardizedFileURL.path), settings: settings)
    }

    /// The command that a new terminal in the Deck runs first: the Deck's own setting `terminalStart`, with the
    /// tab's session name in place of `{session}`. Example: "herdr --session {session}". Nil when there is no such
    /// setting: a plain shell. The setting is the owner's own file, never a vault, where an AI session can write.
    public static func terminalStart(project: String, tab: Int, settings: URL = settingsURL) -> String? {
        guard let command = setting("terminalStart", settings: settings)?.trimmingCharacters(in: .whitespaces), !command.isEmpty else { return nil }
        return command.replacingOccurrences(of: "{session}", with: sessionName(project: project, tab: tab))
    }

    /// A name for a program that keeps sessions, such as herdr or tmux: the project's name in small letters, digits
    /// and "-", then the tab's number from the second tab on. "Frequent Finder", tab 2, is "frequent-finder-2".
    /// It has no character that a shell reads in a special way.
    public static func sessionName(project: String, tab: Int) -> String {
        let words = project.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-")
        return (words.isEmpty ? "project" : words) + (tab > 1 ? "-\(tab)" : "")
    }

    /// The terminal app for "open in a terminal": the Deck's own setting, else the one of the old project list.
    public static func terminal(settings: URL = settingsURL, config: Config?) -> TerminalApp {
        setting("terminal", settings: settings).flatMap(TerminalApp.init(rawValue:)) ?? config?.terminal ?? .terminal
    }

    /// Where the vaults are: `$FF_HUMAN_VAULT` and `$FF_CLAUDE_VAULT` if set (for tests), else in the folder the
    /// owner chose, else in Dropbox.
    public static func resolve(environment: [String: String], settings: URL) -> Vaults {
        let folder = Vaults(in: chosenFolder(settings: settings) ?? firstFolder)
        func url(_ variable: String, _ standard: URL) -> URL {
            environment[variable].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? standard
        }
        return Vaults(human: url("FF_HUMAN_VAULT", folder.human), claude: url("FF_CLAUDE_VAULT", folder.claude))
    }

    public static var standard: Vaults { resolve(environment: ProcessInfo.processInfo.environment, settings: settingsURL) }

    /// True when the app must ask the owner for a folder: nothing says where the vaults are, and they are not
    /// in Dropbox from before. When they are there, that folder is kept as the choice.
    public static func needsFolder(environment: [String: String], settings: URL, firstFolder: URL = firstFolder) -> Bool {
        if environment["FF_HUMAN_VAULT"] != nil || environment["FF_CLAUDE_VAULT"] != nil || chosenFolder(settings: settings) != nil { return false }
        guard FileManager.default.fileExists(atPath: Vaults(in: firstFolder).human.path) else { return true }
        try? choose(firstFolder, settings: settings)
        return false
    }

    /// `markdown` with an `id` line in its properties: after the `type` line, or first. An `id` line with no value
    /// gets the value. A note with no properties gets them. No other part of the text changes.
    public static func addingID(_ id: UUID, to markdown: String) -> String {
        let newline = markdown.contains("\r\n") ? "\r\n" : "\n"
        var lines = markdown.components(separatedBy: newline)
        let line = "id: \(id.uuidString)"
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            if let empty = lines[1..<end].firstIndex(where: { $0.hasPrefix("id:") }) {
                lines[empty] = line
            } else {
                lines.insert(line, at: (lines[1..<end].firstIndex { $0.hasPrefix("type:") }).map { $0 + 1 } ?? 1)
            }
        } else {
            lines.insert(contentsOf: ["---", line, "---"], at: 0)
        }
        return lines.joined(separator: newline)
    }

    /// Gives each of the owner's project notes that has no `id` property one, and returns the names of those notes.
    /// A card keeps its Kanban board through a rename by this id. `known` is the id the project has already, in the
    /// old project list or with its board; a project with none gets the id that is made from its name.
    /// This is the one change the app makes to an owner's note. A note that cannot be read is left for the next start.
    @discardableResult
    public func addIDs(known: (String) -> UUID?) throws -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: human.appendingPathComponent("Projects"), includingPropertiesForKeys: nil)) ?? []
        var changed: [String] = []
        for file in files where file.pathExtension == "md" {
            guard let text = try? String(contentsOf: file, encoding: .utf8), ProjectNote(markdown: text).properties["id"] == nil else { continue }
            let name = file.deletingPathExtension().lastPathComponent
            // A note with no id is a project already, with an id made from its name: `ff` and `pmt` see that id.
            // The note gets the same one, so a board that was made for the project stays with it.
            let new = Vaults.addingID(known(name) ?? Vaults.stableID(for: name), to: text)
            guard ProjectNote(markdown: new).properties["id"] != nil else { continue }
            try Data(new.utf8).write(to: file, options: .atomic)
            changed.append(name)
        }
        return changed.sorted()
    }

    /// The words of the first heading of a note, of any level: `# Reading` gives "Reading". Nil when the note has
    /// no heading. The properties at the top and the code blocks are not looked at.
    public static func firstHeading(in markdown: String) -> String? {
        var lines = markdown.components(separatedBy: .newlines)[...]
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") { lines = lines[(end + 1)...] }
        var fence: String?
        for line in lines {
            guard !isFence(line, &fence), fence == nil, let match = line.wholeMatch(of: #/#{1,6}\s+(.*?)\s*#*\s*/#) else { continue }
            let words = String(match.1)
            if !words.isEmpty { return words }
        }
        return nil
    }

    /// One card per project name, the two vaults merged, without completed projects. Then the web cards: the notes
    /// in `Web/` of the owner's vault. A web card with the name of another card is left out: a name is one card.
    /// Sorted by the `order` property, then by name. Reads files, so call off the main thread.
    public func loadCards() -> [ProjectCard] {
        var cards: [String: ProjectCard] = [:]
        for (vault, isHuman) in [(human, true), (claude, false)] {
            let files = (try? FileManager.default.contentsOfDirectory(at: vault.appendingPathComponent("Projects"), includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension == "md" {
                let name = file.deletingPathExtension().lastPathComponent
                // A note that cannot be read (for example an online-only file with no network) still gets a card.
                let note = ProjectNote(markdown: (try? String(contentsOf: file, encoding: .utf8)) ?? "## Notes\nThis note could not be read.")
                var card = cards[name.lowercased()] ?? ProjectCard(name: name)
                if isHuman { card.human = note } else { card.claude = note }
                cards[name.lowercased()] = card
            }
        }
        let pages = (try? FileManager.default.contentsOfDirectory(at: human.appendingPathComponent("Web"), includingPropertiesForKeys: nil)) ?? []
        for file in pages where file.pathExtension == "md" {
            let fileName = file.deletingPathExtension().lastPathComponent
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            // The note's first heading names the card. A note with no heading has its file name.
            let name = Vaults.firstHeading(in: text) ?? fileName
            guard cards[name.lowercased()] == nil else { continue }
            cards[name.lowercased()] = ProjectCard(name: name, human: ProjectNote(markdown: text), isWeb: true, noteName: fileName)
        }
        func order(_ card: ProjectCard) -> Int { card.property("order").flatMap { Int($0) } ?? .max }
        return cards.values.filter { $0.property("status") != "completed" }.sorted {
            (order($0), "") != (order($1), "") ? order($0) < order($1) : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// The picture of each card in a theme, by card name in lower case.
    /// `Settings.md` in the AI's vault names the theme; see `currentTheme(top:)`. `Themes/<theme>.md` has one
    /// `## Card Name` group per card, and the first picture line in a group is that card's picture.
    /// Empty when there is no theme, or when the theme has the property `pictures: none`.
    /// Reads files, so call off the main thread.
    public func themePictures(top: Bool = false) -> [String: URL] {
        guard let theme = currentTheme(top: top), let note = note("Themes/\(theme).md"), note.properties["pictures"] != "none" else { return [:] }
        var pictures: [String: URL] = [:]
        for section in note.sections {
            for case .image(_, let target, _) in section.lines {
                guard let url = Vaults.pictureURL(target, in: claude) else { continue }
                pictures[section.title.lowercased()] = url
                break
            }
        }
        return pictures
    }

    /// The picture of each card, by card name in lower case. The Today card is "": no note can have that name.
    /// Its group in a theme note has the title "Today".
    /// A card has, in this order: the note's own `picture` property (a path in the note's vault, or an address);
    /// the picture of its `## Card Name` group in the theme; and, on the top level only (the Today card and the
    /// cards with no note of the owner's), one of the theme's other pictures. A project card with no group has none.
    /// With two themes, the top level takes its pictures from its own theme.
    /// At night a picture file gives way to the file next to it with `-night` in its name
    /// (`rain.jpg` to `rain-night.jpg`), when there is one. Reads files, so call off the main thread.
    public func pictures(for cards: [ProjectCard], at date: Date = .now) -> [String: URL] {
        let projects = themePictures(), top = usesTwoThemes() ? themePictures(top: true) : projects
        var pictures: [String: URL] = [:]
        for card in cards where card.isProject { pictures[card.name.lowercased()] = projects[card.name.lowercased()] }
        // A top-level card with no group of its own takes one of the theme's pictures: the same one each time,
        // and a different one for each card while the theme has enough.
        let pool = Set(top.values).sorted { $0.path < $1.path }
        let names = ([""] + cards.filter { !$0.isProject }.map { $0.name.lowercased() }).sorted()
        // The Today card has no note and so no name. Its group in a theme is `## Today`.
        for (place, name) in names.enumerated() {
            pictures[name] = top[name.isEmpty ? "today" : name] ?? (pool.isEmpty ? nil : pool[place % pool.count])
        }
        for card in cards {
            let own = card.human?.properties["picture"].flatMap { Vaults.pictureURL($0, in: human) }
                ?? card.claude?.properties["picture"].flatMap { Vaults.pictureURL($0, in: claude) }
            if let own { pictures[card.name.lowercased()] = own }
        }
        // ponytail: night is 18:00 to 06:00 by this Mac's clock. Use the forecast's sunrise and sunset
        // when that is not close enough, or when the place is in another time zone.
        guard !(6..<18).contains(Calendar.current.component(.hour, from: date)) else { return pictures }
        return pictures.mapValues { day in
            let night = day.deletingLastPathComponent()
                .appendingPathComponent("\(day.deletingPathExtension().lastPathComponent)-night.\(day.pathExtension)")
            return day.isFileURL && FileManager.default.fileExists(atPath: night.path) ? night : day
        }
    }

    /// `Settings.md` in the AI's vault has `two-themes: yes`: the top level (the Today card and the dynamic cards)
    /// has a theme of its own, `cards-theme`, and `theme` is for the project cards. Else `theme` is for all cards.
    public func usesTwoThemes() -> Bool { note("Settings.md")?.properties["two-themes"]?.lowercased() == "yes" }

    /// The theme that `Settings.md` names: for the project cards, or with `top` for the top level.
    /// With one theme for all cards the two are the same. Nil when the note names none.
    public func currentTheme(top: Bool = false) -> String? {
        let settings = note("Settings.md")?.properties
        return (top && settings?["two-themes"]?.lowercased() == "yes" ? settings?["cards-theme"] : nil) ?? settings?["theme"]
    }

    /// The names of the daily jobs: the prompt notes in `Scheduled/` of the AI's vault, in the order of the alphabet.
    public func jobNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(at: claude.appendingPathComponent("Scheduled"), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "md" }.map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The names of the script cards: the programs in `Scripts/` of the owner's vault that may run, without their ending.
    public func scriptNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(at: human.appendingPathComponent("Scripts"), includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") && FileManager.default.isExecutableFile(atPath: $0.path) && !$0.hasDirectoryPath }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The names of all themes: the notes in `Themes/` of the AI's vault, in the order of the alphabet.
    public func themeNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(at: claude.appendingPathComponent("Themes"), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "md" }.map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Makes `name` the current theme: writes the `theme` property of `Settings.md`, or with `top` and two themes
    /// the `cards-theme` property. The file's other lines stay.
    public func setTheme(_ name: String, top: Bool = false) throws {
        let url = claude.appendingPathComponent("Settings.md")
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let key = top && usesTwoThemes() ? "cards-theme" : "theme"
        try Data(NoteEditor.setProperty(key, name, in: text).utf8).write(to: url, options: .atomic)
    }

    private func note(_ path: String) -> ProjectNote? {
        (try? String(contentsOf: claude.appendingPathComponent(path), encoding: .utf8)).map(ProjectNote.init(markdown:))
    }

    /// Where a picture named in a note is: a web address, a path on disk, or a file in the note's vault.
    /// Like Obsidian, a bare file name is found anywhere in the vault. Nil when the vault has no such file.
    /// Looks through the vault's folders, so call off the main thread.
    public static func pictureURL(_ target: String, in vault: URL) -> URL? {
        let resource = Resource(label: "", target: target)
        switch resource.kind {
        case .url: return URL(string: resource.location)
        case .file, .folder, .repo: return URL(fileURLWithPath: resource.location)
        case .other: return nil
        case .note:
            let direct = vault.appendingPathComponent(resource.location)
            if FileManager.default.fileExists(atPath: direct.path) { return direct }
            guard let files = FileManager.default.enumerator(at: vault, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
            for case let file as URL in files where file.lastPathComponent == direct.lastPathComponent { return file }
            return nil
        }
    }

    /// A link that opens `file` (a path inside the vault, without `.md`) in Obsidian, or only the vault.
    /// The folder must already be open in Obsidian as a vault.
    public static func obsidianURL(vault: URL, file: String? = nil) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#")
        func escape(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text }
        return "obsidian://open?vault=\(escape(vault.lastPathComponent))" + (file.map { "&file=\(escape($0))" } ?? "")
    }
}

/// Something a card can open.
public struct Resource: Hashable, Sendable {
    public enum Kind: Sendable { case url, repo, folder, file, note, other }

    public var label: String
    /// The text of the list item around its link, for a small line below the label. Empty when there is none.
    public var detail = ""
    public var kind: Kind
    /// A web or other address (`url`, `other`), an absolute path (`repo`, `folder`, `file`),
    /// or a note's path inside its vault without `.md` (`note`).
    public var location: String

    /// The kind comes from the target: a web address, a path on disk (or `file://` address),
    /// another address such as `mailto:`, or else the name of a note in the same vault.
    public init(label: String, target: String) {
        var target = target.trimmingCharacters(in: .whitespaces)
        if target.hasPrefix("<"), target.hasSuffix(">") { target = String(target.dropFirst().dropLast()) }
        self.label = label.isEmpty ? target : label
        let scheme = target.prefixMatch(of: #/([A-Za-z][A-Za-z0-9+.\-]*):/#).map { $0.1.lowercased() }
        if let scheme, scheme != "file" {
            kind = scheme == "http" || scheme == "https" ? .url : .other
            location = target
            return
        }
        // ponytail: a raw path is percent-decoded too, so a file name with a literal "%20" in it cannot be linked.
        let decoded = scheme == nil ? target.removingPercentEncoding ?? target
            : URL(string: target)?.path ?? String(target.dropFirst("file://".count)).removingPercentEncoding ?? target
        let path = (decoded as NSString).expandingTildeInPath
        if path.hasPrefix("/") {
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            kind = exists && isDirectory.boolValue ? (Git.isRepository(at: path) ? .repo : .folder) : .file
            location = path
        } else {
            kind = .note
            location = path.hasSuffix(".md") ? String(path.dropLast(3)) : path
        }
    }

    /// The folder that Finder or a terminal opens for this item: the folder or the repository itself, or the folder
    /// that a file is in. Nil for an item that is not on the disk.
    public var folder: String? {
        switch kind {
        case .repo, .folder: location
        case .file: (location as NSString).deletingLastPathComponent
        case .url, .note, .other: nil
        }
    }

    /// A list item that is one link: `[label](target)`, `[[Note]]`, `[[Note|label]]`, or a bare web address.
    /// The link's text is the label and the text around the link is the detail. Nil for an item with no link, with several links, with a picture,
    /// or with a link to a heading on the same card (`#id`).
    init?(item: String) {
        let links = item.matches(of: #/\[([^\]]*)\]\((<[^>]*>|[^)\s]*)\)/#)
        let notes = item.matches(of: #/\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|([^\]]*))?\]\]/#)
        if links.count == 1, notes.isEmpty, let m = links.first, !item[..<m.range.lowerBound].hasSuffix("!"), !m.2.hasPrefix("#") {
            self.init(label: String(m.1), target: String(m.2))
            detail = Self.detail(of: item, without: m.range)
        } else if notes.count == 1, links.isEmpty, let m = notes.first, !item[..<m.range.lowerBound].hasSuffix("!") {
            self.init(label: String(m.2 ?? m.1), target: String(m.1))
            detail = Self.detail(of: item, without: m.range)
            kind = .note
            location = String(m.1)
        } else if item.wholeMatch(of: #/https?:\/\/\S+/#) != nil {
            self.init(label: item, target: item)
        } else {
            return nil
        }
    }

    /// The item without its link, and without the dash or colon that joined the two.
    private static func detail(of item: String, without link: Range<String.Index>) -> String {
        [item[..<link.lowerBound], item[link.upperBound...]]
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t—–-:·,|")) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// One `## Heading` of a project note, as the lines under it in the order written.
public struct NoteSection: Equatable, Sendable {
    public enum Line: Equatable, Sendable {
        /// A list item that is one link: something to open. `indent` is how deep the item is nested.
        case resource(Resource, indent: Int)
        /// Any other list item: its marker ("•", "1.", "☐" or "☑") and its Markdown text.
        case item(marker: String, text: String, indent: Int)
        /// `id` is from `### Heading {#id}`; a link to `#id` goes to the heading.
        case heading(level: Int, text: String, id: String? = nil)
        case quote(String)
        /// A line inside a ``` or ~~~ fence, kept as written.
        case code(String)
        case rule
        /// A table. Every cell is Markdown text. `align` has one entry per column of the line of dashes.
        case table(header: [String], align: [Align] = [], rows: [[String]])
        /// A line with `: definition` lines after it.
        case term(String)
        case definition(String)
        /// `[^id]: text`, the note for the mark `[^id]` in the text.
        case footnote(id: String, text: String)
        /// A picture on a line or in a list item of its own. See `Vaults.pictureURL` for the target.
        case image(alt: String, target: String, indent: Int)
        /// A line of Markdown text. Empty for a blank line between paragraphs.
        case text(String)
    }

    public enum Align: Sendable { case left, center, right }

    public var title: String
    public var lines: [Line]

    public init(title: String, lines: [Line] = []) {
        self.title = title
        self.lines = lines
    }

    public var resources: [Resource] {
        lines.compactMap { if case .resource(let resource, _) = $0 { resource } else { nil } }
    }

    /// The title and the lines as plain text, as a card shows them, for the clipboard: no marks for bold, links or
    /// code. A table has a tab between its cells. A rule and a picture have no words, so they are not there.
    public var plainText: String {
        func pad(_ indent: Int) -> String { String(repeating: "  ", count: indent) }
        let body = lines.compactMap { line -> String? in
            switch line {
            case .resource(let resource, let indent):
                pad(indent) + [resource.label, resource.detail].filter { !$0.isEmpty }.map(Self.plain).joined(separator: " · ")
            case .item(let marker, let text, let indent): pad(indent) + marker + " " + Self.plain(text)
            case .heading(_, let text, _), .quote(let text), .term(let text), .text(let text): Self.plain(text)
            case .definition(let text): "  " + Self.plain(text)
            case .code(let text): text
            case .footnote(let id, let text): "[\(id)] " + Self.plain(text)
            case .table(let header, _, let rows): ([header] + rows).map { $0.map(Self.plain).joined(separator: "\t") }.joined(separator: "\n")
            case .rule, .image: nil
            }
        }
        return ((title.isEmpty ? [] : [title]) + body).joined(separator: "\n")
    }

    /// Markdown text as its words only.
    private static func plain(_ text: String) -> String {
        let linked = text.replacing(#/\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|([^\]]*))?\]\]/#) { String($0.2 ?? $0.1) }
        let options = AttributedString.MarkdownParsingOptions(allowsExtendedAttributes: true, interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: ExtendedMarkdown.inline(linked), options: options)).map { String($0.characters) } ?? text
    }

    /// Sorts raw note lines into `Line`s. An item is nested when it starts further right than the item
    /// before it, by any number of spaces or tabs, the way Obsidian shows it.
    static func parse(_ raw: [String]) -> [Line] {
        var lines: [Line] = []
        var levels: [Int] = []
        var fence: String?
        var next = 0
        while next < raw.count {
            let line = raw[next]
            next += 1
            let body = line.drop { $0 == " " || $0 == "\t" }
            if isFence(line, &fence) { continue }
            if fence != nil {
                lines.append(.code(line))
                continue
            }
            switch NoteLine(String(body)) {
            case .item(_, var marker, var text):
                let width = line.prefix(line.count - body.count).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                while let last = levels.last, last > width { levels.removeLast() }
                if levels.last != width { levels.append(width) }
                let indent = levels.count - 1
                if let box = text.prefixMatch(of: #/\[([ xX])\]\s+/#) {
                    marker = box.1 == " " ? "☐" : "☑"
                    text = String(text[box.range.upperBound...])
                }
                if let picture = picture(text) {
                    lines.append(.image(alt: picture.alt, target: picture.target, indent: indent))
                } else {
                    lines.append(Resource(item: text).map { .resource($0, indent: indent) } ?? .item(marker: marker, text: text, indent: indent))
                }
            case .heading(let level, let text):
                levels = []
                let id = text.firstMatch(of: #/\s*\{#([^}\s]+)\}\s*$/#)
                lines.append(.heading(level: level, text: id.map { String(text[..<$0.range.lowerBound]) } ?? text, id: id.map { String($0.1) }))
            case .text(let text):
                if text.isEmpty {
                    if lines.last != .text("") { lines.append(.text("")) }
                    continue
                }
                levels = []
                if let note = text.wholeMatch(of: #/\[\^([^\]\s]+)\]:\s*(.*)/#) {
                    lines.append(.footnote(id: String(note.1), text: String(note.2)))
                } else if text.hasPrefix(": ") {
                    // A definition: the line of text before it is its term.
                    if case .text(let term) = lines.last, !term.isEmpty { lines[lines.count - 1] = .term(term) }
                    lines.append(.definition(text.dropFirst(2).trimmingCharacters(in: .whitespaces)))
                } else if text.contains("|"), next < raw.count, raw[next].wholeMatch(of: #/\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*/#) != nil {
                    // A table: this line is its header, the next its line of dashes, then rows while lines have "|".
                    // A colon at an end of the dashes puts the column on that side; at both ends, in the middle.
                    let align: [Align] = cells(raw[next]).map { $0.hasSuffix(":") ? ($0.hasPrefix(":") ? .center : .right) : .left }
                    next += 1
                    var rows: [[String]] = []
                    while next < raw.count, raw[next].contains("|") {
                        rows.append(cells(raw[next]))
                        next += 1
                    }
                    lines.append(.table(header: cells(text), align: align, rows: rows))
                } else if let picture = picture(text) {
                    lines.append(.image(alt: picture.alt, target: picture.target, indent: 0))
                } else if text.hasPrefix(">") {
                    lines.append(.quote(text.dropFirst().trimmingCharacters(in: .whitespaces)))
                } else if text.wholeMatch(of: #/(-{3,}|\*{3,}|_{3,})/#) != nil {
                    lines.append(.rule)
                } else {
                    lines.append(.text(text))
                }
            }
        }
        while lines.first == .text("") { lines.removeFirst() }
        while lines.last == .text("") { lines.removeLast() }
        return lines
    }

    /// The cells of one table row. `\|` is a bar inside a cell, as Obsidian writes it.
    private static func cells(_ row: String) -> [String] {
        var row = row.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\|", with: "\u{0}")
        if row.hasPrefix("|") { row.removeFirst() }
        if row.hasSuffix("|") { row.removeLast() }
        return row.components(separatedBy: "|").map { $0.replacingOccurrences(of: "\u{0}", with: "|").trimmingCharacters(in: .whitespaces) }
    }

    /// Text that is only a picture: `![alt](target)`, or Obsidian's `![[file.png]]`. A size after `|` is dropped.
    /// `![[Some note]]` is not a picture.
    private static func picture(_ text: String) -> (alt: String, target: String)? {
        if let m = text.wholeMatch(of: #/!\[([^\]|]*)(?:\|[^\]]*)?\]\((<[^>]*>|[^)\s]*)(?:\s+"[^"]*")?\)/#) {
            return (String(m.1), String(m.2))
        }
        if let m = text.wholeMatch(of: #/!\[\[([^\]|]+)(?:\|[^\]]*)?\]\]/#),
           ["png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "bmp"].contains((String(m.1) as NSString).pathExtension.lowercased()) {
            return ((String(m.1) as NSString).lastPathComponent, String(m.1))
        }
        return nil
    }
}

/// True when `line` opens or closes a code block. `fence` is the open block's marker: ``` or ~~~.
func isFence(_ line: String, _ fence: inout String?) -> Bool {
    let body = line.drop { $0 == " " || $0 == "\t" }
    if let open = fence {
        if body.hasPrefix(open) { fence = nil }
        return fence == nil
    }
    fence = ["```", "~~~"].first { body.hasPrefix($0) }
    return fence != nil
}

/// A project note: flat `key: value` properties between `---` lines, then sections.
public struct ProjectNote: Equatable, Sendable {
    public var properties: [String: String] = [:]
    /// Sections with nothing in them are left out. Lines before the first heading are a section with no title.
    public var sections: [NoteSection] = []

    public init(markdown: String) {
        var lines = markdown.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }[...]
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            for line in lines[1..<end] where !line.hasPrefix("#") {
                guard let colon = line.firstIndex(of: ":") else { continue }
                var value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if value.count >= 2, let quote = value.first, quote == "\"" || quote == "'", value.last == quote {
                    value = String(value.dropFirst().dropLast())
                }
                if !value.isEmpty { properties[line[..<colon].trimmingCharacters(in: .whitespaces)] = value }
            }
            lines = lines[(end + 1)...]
        }
        var raw: [(title: String, lines: [String])] = [("", [])]
        var fence: String?
        for line in lines {
            if !isFence(line, &fence), fence == nil, line.hasPrefix("## ") {
                raw.append((line.dropFirst(3).trimmingCharacters(in: .whitespaces), []))
            } else {
                raw[raw.count - 1].lines.append(line)
            }
        }
        sections = raw.map { NoteSection(title: $0.title, lines: NoteSection.parse($0.lines)) }.filter { !$0.lines.isEmpty }
    }
}

/// What one card shows: the owner's note, the AI's note, or both.
public struct ProjectCard: Identifiable, Equatable, Sendable {
    /// The card's name: the note's file name without `.md`, or for a web card the note's first heading.
    public var name: String
    public var human: ProjectNote?
    public var claude: ProjectNote?
    /// The owner's note is in `Web/`, not in `Projects/`: the card shows web pages. See `webTabs`.
    public var isWeb = false
    /// The file name of the owner's note, without `.md`, when it is not the card's name: a web card has the name
    /// of its note's first heading.
    public var noteName: String?
    public var id: String { name }

    public init(name: String, human: ProjectNote? = nil, claude: ProjectNote? = nil, isWeb: Bool = false, noteName: String? = nil) {
        self.name = name
        self.human = human
        self.claude = claude
        self.isWeb = isWeb
        self.noteName = noteName
    }

    /// The owner's value, else the AI's.
    public func property(_ key: String) -> String? { human?.properties[key] ?? claude?.properties[key] }

    /// The card is a project of the owner's: their note in `Projects/` makes it.
    /// The top level of the Deck has every other card.
    public var isProject: Bool { human != nil && !isWeb }

    /// The tabs of a web card, at most 9: each list item of its note that is one link to an https address, in the
    /// order of the note. The link's words are the tab's name; a link with no words has the site's name.
    /// An address is a tab one time only. Empty when the card is no web card, or when its note names no web page.
    /// A web card is a note in `Web/` of the owner's vault only, so an AI session cannot make the Deck load a page.
    public var webTabs: [WebTab] {
        guard isWeb, let human else { return [] }
        var tabs: [WebTab] = []
        for resource in human.sections.flatMap(\.resources) where resource.kind == .url {
            guard let address = URL(string: resource.location), address.scheme?.lowercased() == "https", let host = address.host, !host.isEmpty,
                  !tabs.contains(where: { $0.address == address }) else { continue }
            let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            tabs.append(WebTab(name: resource.label == resource.location ? site : resource.label, address: address))
        }
        return Array(tabs.prefix(9))
    }

    /// What makes the card. The job that wrote the card says it in the `type` property.
    /// `jobs` are the names of the prompt notes in `Scheduled/`: a card from before that property is found by its name.
    public func kind(jobs: [String]) -> CardKind {
        if human != nil { return isWeb ? .web : .project }
        if let kind = claude?.properties["type"].flatMap({ CardKind(rawValue: $0.capitalized) }), kind != .project { return kind }
        return jobs.contains { $0.caseInsensitiveCompare(name) == .orderedSame } ? .prompt : .claude
    }
}

/// One tab of a web card: its name and its https address.
public struct WebTab: Equatable, Sendable {
    public var name: String
    public var address: URL

    public init(name: String, address: URL) {
        self.name = name
        self.address = address
    }
}

/// What makes a card. The raw value is the word the Deck shows in the card's corner.
public enum CardKind: String, Sendable {
    /// The owner's note. The AI can add groups to it.
    case project = "Project"
    /// A prompt in `Scheduled/`: the daily job asks Claude and writes the card.
    case prompt = "Prompt"
    /// A program in `Scripts/` of the owner's vault: the daily job runs it, and what it prints is the card.
    case script = "Script"
    /// A note in `Web/` of the owner's vault: the card shows web pages.
    case web = "Web"

    /// The least time between two runs of a card by hand, in seconds. Nil for a card that nothing runs.
    /// A script asks a free web service, and a prompt costs money, so key R does not run them over and over.
    public var gap: TimeInterval? {
        switch self {
        case .script: 5 * 60
        case .prompt: 30 * 60
        case .project, .claude, .web: nil
        }
    }

    /// The wait for a prompt card that shows a task that is now finished: the card is out of date, so it may run sooner.
    public static let staleGap: TimeInterval = 5 * 60

    /// The whole minutes to wait before the card may run again, when its last run was at `last`. 0 when it may run now.
    /// `gap` is another least time than the kind's own.
    public func minutesToWait(last: Date?, now: Date = .now, gap: TimeInterval? = nil) -> Int {
        guard let gap = gap ?? self.gap, let last else { return 0 }
        return max(0, Int(((gap - now.timeIntervalSince(last)) / 60).rounded(.up)))
    }
    /// A note that an AI session wrote, with no owner's note and no prompt.
    case claude = "Claude"
}

/// FNV-1a. The same on every run, unlike `Hasher`, so a name always draws the same picture.
public func stableHash(_ text: String) -> UInt64 {
    text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
}
