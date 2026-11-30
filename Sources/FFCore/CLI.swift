import Foundation

public enum CLI {
    public static let usage = """
    usage:
      ff list [--json]                      show all projects
      ff add <path> [--name "Name"] [--id UUID]  add a project (name defaults to the folder name)
      ff add --name "Name" [--id UUID]           add a project with no folder (only repos, files, links)
      ff remove <name>
      ff rename <name> <new-name>
      ff activate <name>                    show the project in the menu again (the default)
      ff deactivate <name>                  hide the project from the menu
      ff set-path <name> <path>
      ff set-path <name> --none             remove the project's folder
      ff file add <name> <file>...          add key files or folders (any location)
      ff file remove <name> <file>...
      ff repo add <name> <path>...          add git repositories with their own status
      ff repo remove <name> <path>...
      ff repo find <name>                   add every repository up to 3 levels below the project
      ff url add <name> <url> [--label "Label"]
      ff url remove <name> <url>
      ff notes <name>                       show the project's notes
      ff notes <name> "text"                replace the project's notes
      ff notes <name> --none                remove the project's notes
      ff terminal [terminal|iterm]          show or set the terminal app
      ff file|repo|url|notes ... --claude   change the AI's note of the project, not the owner's (see below)
      ff deck cards [--json]                show the cards of Frequent Finder Deck
      ff deck card <name> [--json]          show what is on one card
      ff deck theme                         show the Deck's theme, and the themes there are
      ff deck theme <name>                  change the Deck's theme
      ff deck jobs                          show the jobs that fill cards
      ff deck job <name>                    run one job now
      ff deck repos                         show the git state of the repositories on the cards
      ff deck commits [days]                show the commits of the last days (7) in those repositories
      ff deck stats [days]                  count the commits, pushes and pull requests of the last days (7)
      ff deck folder                        show the folder of the Deck's two vaults
      ff help

    A command that changes a project also changes its note in Frequent Finder Deck, in the FF Human vault.
    Only a person at a terminal may do that. With --claude, file, repo, url and notes change only the
    project's note in the FF Claude vault, which its card shows as "From Claude".

    Config file: ~/.config/frequent-finder/projects.json (override with FF_CONFIG)
    """

    /// Runs one command. Returns text for stdout. Saves only if the config changed.
    /// `vaults` are the Deck's vaults: a change to a project goes to its note there too. With nil, only the
    /// project list changes, and the `deck` commands use the vaults of this Mac.
    /// `mayWriteOwner` says that a person at a terminal runs the command: only then an owner's note is changed.
    public static func run(_ argv: [String], store: ConfigStore, cwd: String, vaults: Vaults? = nil,
                           mayWriteOwner: Bool = false) throws -> String {
        var args = argv
        let json = takeFlag("--json", from: &args)
        let forClaude = takeFlag("--claude", from: &args)
        let none = takeFlag("--none", from: &args)
        let name = try takeOption("--name", from: &args)
        let label = try takeOption("--label", from: &args)
        let idText = try takeOption("--id", from: &args)
        let id = try idText.map { text in
            guard let id = UUID(uuidString: text) else { throw FFError.usage(usage) }
            return id
        }
        guard let command = args.first else { throw FFError.usage(usage) }
        let a = Array(args.dropFirst())
        if ["help", "--help", "-h"].contains(command) { return usage }
        // The Deck's commands work on the vaults, not on the project list.
        if command == "deck" { return try runDeck(a, vaults: vaults ?? .standard, json: json) }
        // The AI's note of a project: the project list and the owner's note are not touched.
        if forClaude { return try runClaude(command, a, vaults: vaults ?? .standard, label: label, none: none, cwd: cwd) }

        var config = try store.load()
        let before = config
        var output = ""

        switch command {
        case "list": output = try list(a, config: config, json: json)
        case "set-path": try runSetPath(a, config: &config, noFolder: none, cwd: cwd)
        case "file": try runFile(a, config: &config, cwd: cwd)
        case "repo": output = try runRepo(a, config: &config, cwd: cwd)
        case "url": try runURL(a, config: &config, label: label)
        case "notes": output = try runNotes(a, config: &config, none: none)
        case "terminal": output = try runTerminal(a, config: &config)
        default: try runProject(command, a, config: &config, name: name, id: id, cwd: cwd)
        }

        // The notes first: when one cannot be written, the project list is not changed either.
        if let vaults, config != before { try mirror(from: before, to: config, vaults: vaults, mayWriteOwner: mayWriteOwner) }
        if config != before { try store.save(config, changedFrom: before) }
        // The Deck keeps the terminal app in its own settings, so it has it when the old project list is gone.
        if vaults != nil, config.terminal != before.terminal, Vaults.chosenFolder() != nil { try? Vaults.set("terminal", to: config.terminal.rawValue) }
        return output
    }

    // MARK: The Deck's notes

    /// A removed project's note goes to the macOS Trash, so it can come back. Tests give another place.
    static var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    /// Makes each project's note in the owner's vault follow the change to the project list: a new project gets a
    /// note, a removed one's note goes to the macOS Trash, and a changed one's note gets the same small change.
    /// A project with no note is left alone. Throws `ownerOnly`, before any write, when a note must change and
    /// no person runs the command.
    private static func mirror(from before: Config, to after: Config, vaults: Vaults, mayWriteOwner: Bool) throws {
        let fm = FileManager.default
        let folder = vaults.human.appendingPathComponent("Projects")
        guard fm.fileExists(atPath: folder.path) else { return }
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "md" }
        /// A project's note: the one with its id, else the one with its name.
        func note(of project: Project) -> URL? {
            files.first { (try? String(contentsOf: $0, encoding: .utf8)).map { ProjectNote(markdown: $0).properties["id"] } == project.id.uuidString }
                ?? files.first { $0.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(VaultSetup.fileName(for: project.name)) == .orderedSame }
        }
        var work: [() throws -> Void] = []
        for old in before.projects where !after.projects.contains(where: { $0.id == old.id }) {
            if let file = note(of: old) { work.append { try moveToTrash(file) } }
        }
        for (index, new) in after.projects.enumerated() {
            guard let old = before.projects.first(where: { $0.id == new.id }) else {
                let file = folder.appendingPathComponent(VaultSetup.fileName(for: new.name) + ".md")
                work.append { try Data(new.noteMarkdown(order: index + 1).utf8).write(to: file, options: .withoutOverwriting) }
                continue
            }
            guard old != new, let file = note(of: old) else { continue }
            work.append { try change(file, from: old, to: new, vaults: vaults) }
        }
        guard !work.isEmpty else { return }
        guard mayWriteOwner else { throw FFError.ownerOnly }
        try work.forEach { try $0() }
    }

    /// Changes one owner's note for one changed project. A new name also goes to the AI's note and to the themes.
    // ponytail: a new project folder does not move the note's file links that were inside the old folder.
    private static func change(_ file: URL, from old: Project, to new: Project, vaults: Vaults) throws {
        var text = try String(contentsOf: file, encoding: .utf8)
        if old.path != new.path { text = NoteEditor.setProperty("path", new.path.map(VaultSetup.tilde), in: text) }
        if old.active != new.active { text = NoteEditor.setProperty("status", new.active ? "active" : "paused", in: text) }
        func label(_ item: String) -> String {
            (item.hasPrefix("/") ? (item as NSString).lastPathComponent : item).replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        }
        for (heading, was, now) in [("Files", old.keyFiles, new.keyFiles), ("Repos", old.repos, new.repos)] {
            for item in was where !now.contains(item) { text = NoteEditor.removeItem(target: old.fullPath(of: item), under: heading, in: text) ?? text }
            for item in now where !was.contains(item) {
                text = NoteEditor.addItem("[\(label(item))](\(VaultSetup.fileLink(new.fullPath(of: item))))", under: heading, in: text)
            }
        }
        for url in old.urls where !new.urls.contains(url) { text = NoteEditor.removeItem(target: url.url, under: "Links", in: text) ?? text }
        for url in new.urls where !old.urls.contains(url) {
            text = NoteEditor.addItem("[\(label(url.title))](\(VaultSetup.linkSafe(url.url)))", under: "Links", in: text)
        }
        if old.notes != new.notes {
            // Headings go two levels down, so a "## " line in the notes does not start a new group.
            let body = new.notes.flatMap { $0.isEmpty ? nil : $0 }?.components(separatedBy: "\n")
                .map { $0.wholeMatch(of: #/#{1,6}\s.*/#) == nil ? $0 : "##" + $0 }.joined(separator: "\n")
            text = NoteEditor.setGroup("Notes", body: body, in: text)
        }
        try Data(text.utf8).write(to: file, options: .atomic)
        guard old.name != new.name else { return }
        let fm = FileManager.default
        let was = file.deletingPathExtension().lastPathComponent, name = VaultSetup.fileName(for: new.name)
        try fm.moveItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent(name + ".md"))
        // The AI's note and the theme pictures belong to the card by its name.
        let theirs = vaults.claude.appendingPathComponent("Projects/\(was).md")
        if fm.fileExists(atPath: theirs.path) { try? fm.moveItem(at: theirs, to: theirs.deletingLastPathComponent().appendingPathComponent(name + ".md")) }
        for theme in (try? fm.contentsOfDirectory(at: vaults.claude.appendingPathComponent("Themes"), includingPropertiesForKeys: nil)) ?? [] where theme.pathExtension == "md" {
            guard let themeText = try? String(contentsOf: theme, encoding: .utf8) else { continue }
            let renamed = NoteEditor.renameGroup(was, to: name, in: themeText)
            if renamed != themeText { try? Data(renamed.utf8).write(to: theme, options: .atomic) }
        }
    }

    /// `--claude`: changes the AI's note of a card, `FF Claude/Projects/<Card Name>.md`. The card shows what is in it
    /// as "From Claude". Only for file, repo, url and notes: the other commands are the owner's.
    private static func runClaude(_ command: String, _ a: [String], vaults: Vaults, label: String?, none: Bool, cwd: String) throws -> String {
        guard ["file", "repo", "url", "notes"].contains(command), a.count >= 1 else { throw FFError.usage(usage) }
        let named = command == "notes" ? a[0] : a.count >= 2 ? a[1] : ""
        guard let card = vaults.loadCards().first(where: { $0.name.caseInsensitiveCompare(named) == .orderedSame }) else { throw FFError.noSuchProject(named) }
        let file = vaults.claude.appendingPathComponent("Projects/\(card.name).md")
        var text = (try? String(contentsOf: file, encoding: .utf8)) ?? "---\ntype: project\n---\n"
        func absolute(_ path: String) -> String {
            let path = (path as NSString).expandingTildeInPath
            return URL(fileURLWithPath: path.hasPrefix("/") ? path : cwd + "/" + path).standardizedFileURL.path
        }
        func link(_ path: String) -> String { "[\((path as NSString).lastPathComponent)](\(VaultSetup.fileLink(path)))" }
        var output = ""
        switch (command, a[0]) {
        case ("file", "add"), ("repo", "add"):
            try expect(a.count >= 3)
            for path in a.dropFirst(2).map(absolute) {
                guard FileManager.default.fileExists(atPath: path) else { throw FFError.fileNotFound(path) }
                if command == "repo", !Git.isRepository(at: path) { throw FFError.notARepository(path) }
                text = NoteEditor.addItem(link(path), under: command == "repo" ? "Repos" : "Files", in: text)
            }
        case ("file", "remove"), ("repo", "remove"):
            try expect(a.count >= 3)
            for path in a.dropFirst(2).map(absolute) {
                guard let next = NoteEditor.removeItem(target: path, under: command == "repo" ? "Repos" : "Files", in: text) else { throw FFError.notInList(path) }
                text = next
            }
        case ("url", "add"):
            try expect(a.count == 3)
            guard let url = URL(string: a[2]), url.scheme != nil else { throw FFError.badURL(a[2]) }
            text = NoteEditor.addItem("[\(label ?? a[2])](\(VaultSetup.linkSafe(a[2])))", under: "Links", in: text)
        case ("url", "remove"):
            try expect(a.count == 3)
            guard let next = NoteEditor.removeItem(target: a[2], under: "Links", in: text) else { throw FFError.notInList(a[2]) }
            text = next
        case ("notes", _):
            try expect(a.count <= 2 && !(none && a.count == 2))
            if a.count == 1, !none {
                // Show: the lines of the AI's Notes group.
                output = ProjectNote(markdown: text).sections.first { $0.title.caseInsensitiveCompare("Notes") == .orderedSame }
                    .map { $0.lines.compactMap { if case .text(let line) = $0 { line } else { nil } }.joined(separator: "\n") } ?? ""
                return output
            }
            text = NoteEditor.setGroup("Notes", body: none ? nil : a[1], in: text)
        default:
            throw FFError.usage(usage)
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file, options: .atomic)
        return output
    }

    /// The commands for Frequent Finder Deck. They read the two vaults. `theme <name>` writes the AI's vault.
    private static func runDeck(_ a: [String], vaults: Vaults, json: Bool) throws -> String {
        guard let sub = a.first else { throw FFError.usage(usage) }
        let rest = Array(a.dropFirst())
        switch sub {
        case "cards":
            try expect(rest.isEmpty)
            let cards = vaults.loadCards()
            func from(_ card: ProjectCard) -> String { card.human == nil ? "Claude" : card.claude == nil ? "yours" : "yours and Claude" }
            if json {
                let rows = cards.map { card in
                    ["name": card.name, "from": from(card), "status": card.property("status") ?? "active", "id": card.property("id") ?? ""]
                }
                return String(decoding: try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self)
            }
            if cards.isEmpty { return "No cards. The Deck makes its vaults the first time it starts." }
            return cards.map { "\($0.name)\t\(from($0))\t\($0.property("status") ?? "active")" }.joined(separator: "\n")
        case "card":
            try expect(rest.count == 1)
            guard let card = vaults.loadCards().first(where: { $0.name.caseInsensitiveCompare(rest[0]) == .orderedSame }) else {
                throw FFError.noSuchProject(rest[0])
            }
            return try show(card, json: json)
        case "theme":
            let names = vaults.themeNames()
            if let name = rest.first {
                try expect(rest.count == 1)
                guard let theme = names.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
                    throw FFError.notInList("theme '\(name)' (the themes are: \(names.joined(separator: ", ")))")
                }
                try vaults.setTheme(theme)
                return ""
            }
            let current = vaults.currentTheme()
            return names.map { $0 == current ? "\($0)\t(current)" : $0 }.joined(separator: "\n")
        case "jobs":
            try expect(rest.isEmpty)
            // A script wins over a prompt with the same name, as in the job script.
            let scripts = vaults.scriptNames()
            let jobs = scripts.map { "\($0)\tscript" }
                + vaults.jobNames().filter { name in !scripts.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }.map { "\($0)\tprompt" }
            return jobs.isEmpty ? "No jobs. A job is a prompt note in the Scheduled folder of the FF Claude vault, or a script in the Scripts folder of the FF Human vault."
                : jobs.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: "\n")
        case "job":
            try expect(rest.count == 1)
            guard let job = (vaults.scriptNames() + vaults.jobNames()).first(where: { $0.caseInsensitiveCompare(rest[0]) == .orderedSame }) else {
                throw FFError.notInList("job '\(rest[0])'")
            }
            try runJob(job, vaults: vaults)
            return ""
        case "repos":
            try expect(rest.isEmpty)
            // One line per repository of a card: the card, the folder's name, and its state in words.
            let lines = repositories(vaults).compactMap { card, path in
                Git.status(at: path).map { status in
                    [card, (path as NSString).lastPathComponent, "branch \(status.branch)", "\(status.changes) changed files",
                     "\(status.ahead) commits not pushed", "\(status.behind) commits not pulled"].joined(separator: "\t")
                }
            }
            return lines.isEmpty ? "No repositories on the cards." : lines.joined(separator: "\n")
        case "commits":
            try expect(rest.count <= 1)
            guard let days = rest.isEmpty ? 7 : Int(rest[0]), (1...366).contains(days) else { throw FFError.usage(usage) }
            // One line per commit: the card, the repository, the day, and what the commit says.
            let lines = repositories(vaults).flatMap { card, path in
                Git.log(at: path, days: days).map { "\(card)\t\((path as NSString).lastPathComponent)\t\($0)" }
            }
            return lines.isEmpty ? "No commits in the last \(days) days." : lines.joined(separator: "\n")
        case "stats":
            try expect(rest.count <= 1)
            guard let days = rest.isEmpty ? 7 : Int(rest[0]), (1...366).contains(days) else { throw FFError.usage(usage) }
            // One line per repository that had commits or pushes: the card, then the numbers in words.
            // GitHub is asked only for those repositories.
            func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
            let lines = repositories(vaults).compactMap { card, path -> String? in
                let commits = Git.commitCount(at: path, days: days), pushes = Git.pushCount(at: path, days: days)
                guard commits > 0 || pushes > 0 else { return nil }
                var parts = [(path as NSString).lastPathComponent, count(commits, "commit", "commits"), count(pushes, "push from this Mac", "pushes from this Mac")]
                if let requests = Git.pullRequestCount(at: path, days: days) { parts.append(count(requests, "pull request", "pull requests")) }
                return card + "\t" + parts.joined(separator: " · ")
            }
            return lines.isEmpty ? "No commits or pushes in the last \(days) days." : lines.joined(separator: "\n")
        case "folder":
            try expect(rest.isEmpty)
            return "\(vaults.human.path)\n\(vaults.claude.path)"
        default:
            throw FFError.usage(usage)
        }
    }

    /// Every repository on a card, with the card's name: the project folder when it is a repository, and the things
    /// in the card's notes that are repositories. Each path one time.
    private static func repositories(_ vaults: Vaults) -> [(card: String, path: String)] {
        var seen = Set<String>()
        return vaults.loadCards().flatMap { card -> [(card: String, path: String)] in
            let folder = [card.property("path").map { ($0 as NSString).expandingTildeInPath }].compactMap { $0 }.filter(Git.isRepository)
            let listed = [card.human, card.claude].compactMap { $0 }.flatMap(\.sections).flatMap(\.resources).filter { $0.kind == .repo }.map(\.location)
            return (folder + listed).filter { seen.insert($0).inserted }.map { (card.name, $0) }
        }
    }

    /// One card as text: its groups in the order the Deck shows them, the owner's first, then the AI's.
    /// A thing to open is its label, a tab, and what it opens. Other lines are their text.
    private static func show(_ card: ProjectCard, json: Bool) throws -> String {
        let groups = (card.human?.sections ?? []).map { ($0, false) } + (card.claude?.sections ?? []).map { ($0, true) }
        func text(_ line: NoteSection.Line) -> String? {
            switch line {
            case .resource(let resource, _): [resource.label, resource.location, resource.detail].filter { !$0.isEmpty }.joined(separator: "\t")
            case .item(let marker, let text, _): "\(marker) \(text)"
            case .heading(_, let text, _), .quote(let text), .code(let text), .term(let text), .definition(let text), .text(let text): text.isEmpty ? nil : text
            case .footnote(let id, let text): "[\(id)] \(text)"
            case .image(let alt, let target, _): [alt, target].filter { !$0.isEmpty }.joined(separator: "\t")
            case .table(let header, _, let rows): ([header] + rows).map { $0.joined(separator: "\t") }.joined(separator: "\n  ")
            case .rule: nil
            }
        }
        if json {
            let object: [String: Any] = [
                "name": card.name, "status": card.property("status") ?? "active", "path": card.property("path") ?? "",
                "groups": groups.map { group, fromClaude in
                    ["title": group.title, "from": fromClaude ? "Claude" : "owner", "lines": group.lines.compactMap(text),
                     "opens": group.resources.map { ["label": $0.label, "target": $0.location] }] as [String: Any]
                },
            ]
            return String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
        }
        var lines = ["\(card.name)\t\(card.property("status") ?? "active")"]
        if let path = card.property("path") { lines.append("folder\t\(path)") }
        for (group, fromClaude) in groups {
            lines.append("## \(group.title.isEmpty ? "(no heading)" : group.title)\(fromClaude ? "  (from Claude)" : "")")
            lines += group.lines.compactMap(text).map { "  " + $0 }
        }
        return lines.joined(separator: "\n")
    }

    /// Runs the job script that is in the installed Deck app, for one job, and waits for it.
    private static func runJob(_ name: String, vaults: Vaults) throws {
        let script = "/Applications/FrequentFinderDeck.app/Contents/Resources/deck-jobs.sh"
        guard FileManager.default.isExecutableFile(atPath: script) else {
            throw FFError.launchFailed("the job script is not at \(script). Install the Deck with scripts/make-app.sh --install")
        }
        let job = Process()
        job.executableURL = URL(fileURLWithPath: script)
        job.arguments = [name]
        job.environment = ProcessInfo.processInfo.environment.merging(["FF_CLAUDE_VAULT": vaults.claude.path, "FF_HUMAN_VAULT": vaults.human.path]) { _, new in new }
        try job.run()
        job.waitUntilExit()
        if job.terminationStatus != 0 { throw FFError.launchFailed("the job '\(name)' ended with an error. See ~/Library/Logs/ff-deck-jobs.log") }
    }

    /// Formats the project list as JSON, tab-separated lines, or a hint when empty.
    private static func list(_ a: [String], config: Config, json: Bool) throws -> String {
        try expect(a.isEmpty)
        if json {
            return String(decoding: try config.jsonData(), as: UTF8.self)
        } else if config.projects.isEmpty {
            return "No projects. Add one with: ff add <path>"
        }
        return config.projects.map { "\($0.name)\t\($0.path ?? "(no folder)")\($0.active ? "" : "\t(inactive)")" }
            .joined(separator: "\n")
    }

    /// Handles add, remove, rename, activate and deactivate; anything else is a usage error.
    private static func runProject(_ command: String, _ a: [String], config: inout Config, name: String?, id: UUID?, cwd: String) throws {
        switch command {
        case "add":
            try expect(a.count == 1 || (a.isEmpty && name != nil))
            try config.add(path: a.first, name: name, id: id, cwd: cwd)
        case "remove":
            try expect(a.count == 1)
            try config.remove(a[0])
        case "rename":
            try expect(a.count == 2)
            try config.rename(a[0], to: a[1])
        case "activate", "deactivate":
            try expect(a.count == 1)
            try config.setActive(a[0], command == "activate")
        default:
            throw FFError.usage(usage)
        }
    }

    /// Sets a project's folder, or clears it with --none.
    private static func runSetPath(_ a: [String], config: inout Config, noFolder: Bool, cwd: String) throws {
        if noFolder {
            try expect(a.count == 1)
            try config.clearPath(a[0])
        } else {
            try expect(a.count == 2)
            try config.setPath(a[0], to: a[1], cwd: cwd)
        }
    }

    /// Adds or removes a project's key files.
    private static func runFile(_ a: [String], config: inout Config, cwd: String) throws {
        try expect(a.count >= 3)
        let files = Array(a.dropFirst(2))
        switch a[0] {
        case "add": try config.addFiles(a[1], files, cwd: cwd)
        case "remove": try config.removeFiles(a[1], files, cwd: cwd)
        default: throw FFError.usage(usage)
        }
    }

    /// Adds, removes or finds a project's repositories; only find produces output.
    private static func runRepo(_ a: [String], config: inout Config, cwd: String) throws -> String {
        try expect(a.count >= 2)
        let paths = Array(a.dropFirst(2))
        switch a[0] {
        case "add":
            try expect(!paths.isEmpty)
            try config.addRepos(a[1], paths, cwd: cwd)
        case "remove":
            try expect(!paths.isEmpty)
            try config.removeRepos(a[1], paths, cwd: cwd)
        case "find":
            try expect(paths.isEmpty)
            let added = try config.findRepos(a[1])
            return "Added \(added) \(added == 1 ? "repository" : "repositories")."
        default: throw FFError.usage(usage)
        }
        return ""
    }

    /// Adds or removes a project's link.
    private static func runURL(_ a: [String], config: inout Config, label: String?) throws {
        try expect(a.count == 3)
        switch a[0] {
        case "add": try config.setURL(a[1], url: a[2], label: label)
        case "remove": try config.removeURL(a[1], url: a[2])
        default: throw FFError.usage(usage)
        }
    }

    /// Replaces a project's notes, clears them with --none, or returns them when no text is given.
    private static func runNotes(_ a: [String], config: inout Config, none: Bool) throws -> String {
        try expect(none ? a.count == 1 : (1...2).contains(a.count))
        if none { try config.setNotes(a[0], "") }
        else if a.count == 2 { try config.setNotes(a[0], a[1]) }
        else { return config.projects[try config.index(of: a[0])].notes ?? "" }
        return ""
    }

    /// Sets the terminal app, or returns the current one when no value is given.
    private static func runTerminal(_ a: [String], config: inout Config) throws -> String {
        try expect(a.count <= 1)
        guard let value = a.first else { return config.terminal.rawValue }
        guard let terminal = TerminalApp(rawValue: value.lowercased()) else { throw FFError.usage(usage) }
        config.terminal = terminal
        return ""
    }

    private static func expect(_ ok: Bool) throws {
        if !ok { throw FFError.usage(usage) }
    }

    private static func takeFlag(_ flag: String, from args: inout [String]) -> Bool {
        guard let i = args.firstIndex(of: flag) else { return false }
        args.remove(at: i)
        return true
    }

    private static func takeOption(_ flag: String, from args: inout [String]) throws -> String? {
        guard let i = args.firstIndex(of: flag) else { return nil }
        guard i + 1 < args.count else { throw FFError.usage(usage) }
        let value = args[i + 1]
        args.removeSubrange(i...i + 1)
        return value
    }
}
