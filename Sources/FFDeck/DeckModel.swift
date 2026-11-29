import AppKit
import EventKit
import FFCore
import PMTCore
import Observation

/// One line of a card. `row` is its place in the card's one list of things to open; nil for plain text.
struct CardLine: Identifiable {
    let id: Int
    var line: NoteSection.Line
    var row: Int?
}

/// One heading of a card, from the owner's note or the AI's.
struct CardGroup: Identifiable {
    let id: Int
    var title: String
    var fromClaude: Bool
    var lines: [CardLine]
}

@MainActor @Observable
final class DeckModel {
    private(set) var cards: [ProjectCard] = []
    /// 0 is the Today card. Card `n` is `cards[n - 1]`.
    private(set) var index = 0
    /// The chosen row of the middle card.
    var row = 0
    private(set) var git: [String: GitStatus] = [:]
    /// Pictures from the AI's vault, by card name.
    private(set) var art: [String: CGImage] = [:]
    /// The Kanban boards file, and each card's project id in the old project list, by card name. See DeckBoard.swift.
    var boardsFile = BoardsFile()
    var projectIDs: [String: UUID] = [:]
    /// The board is shown in place of the cards. False again when the middle card changes or has no board.
    var showsBoard = false
    /// The id of the chosen task on the board.
    var taskSelection: String?
    /// What is typed in the board's "new task" field. Nil when the field is not open.
    var newTaskTitle: String?
    /// The task in the board's editor. Nil when the editor is not open.
    var taskDraft: TaskDraft?
    /// The id of the task the board asks about before it deletes it. Nil when it does not ask.
    var deletingTask: String?
    /// What is typed in the task search. Nil when the search is not open. See SearchView.swift.
    var searchText: String?
    /// The place of the chosen task in the search's list.
    var searchChoice = 0
    /// The id of the finished task the search asks about before it brings it back.
    var restoringHit: String?
    /// The column names typed in the "new board" panel, with commas between them. Nil when the panel is not open.
    var boardSetup: String?
    /// The id of the column the arrows went to. It counts when no task is chosen, as in a column with no tasks.
    var columnChoice: String?
    /// The board's column panel: its menu, or the field for a new name. Nil when the panel is not open.
    var columnPanel: ColumnPanel?
    /// The board asks before it deletes itself with all its tasks.
    var deletingBoard = false
    /// The board that shows is the Big Board: the tasks of all projects, in one set of columns. See DeckBoard.swift.
    var bigBoard = false
    /// The project a new task on the Big Board goes to. The "new task" panel there lets the owner change it.
    var newTaskProject: UUID?
    /// The deleted tasks and boards that can still come back. See `PMTCore.Trash`.
    var trash = Trash()
    /// The place of the chosen task in the board's "deleted tasks" panel. Nil when the panel is not open.
    var undeleteChoice: Int?
    /// The local day, for the words of due days and for priorities that a due day raises.
    var today = Day.today()
    /// Today's events, for the first card. Nil when the app may not read the calendars. See `loadAgenda`.
    var agenda: [AgendaItem]?
    @ObservationIgnored let calendars = EKEventStore()
    /// The names of all themes, and the current one. A theme gives each card its picture; see `Vaults.themePictures`.
    private(set) var themes: [String] = []
    private(set) var theme: String?
    /// The names of the prompt notes in `Scheduled/`. A card with one of these names is a prompt card.
    private(set) var jobs: [String] = []
    /// The names of the owner's scripts in `Scripts/`. Each makes a script card.
    private(set) var scripts: [String] = []
    /// The name of the card whose prompt or script runs now, after key R. Nil when none runs.
    private(set) var running: String?
    /// When key R last started each card's run, by card name. A run that fails counts too.
    @ObservationIgnored private var runStarts: [String: Date] = [:]
    var error: String?
    /// The id of a heading the middle card must scroll to; the card sets it back to nil.
    var anchor: String?
    @ObservationIgnored var hide: () -> Void = {}
    /// Set again at the start, after the owner chose the folder for the vaults.
    @ObservationIgnored var vaults = Vaults.standard
    @ObservationIgnored private var artStamps: [String: String] = [:]
    /// The picture file of each card, by card name in lower case. See `Vaults.pictures(for:)`.
    @ObservationIgnored private var pictures: [String: URL] = [:]

    var count: Int { cards.count + 1 }
    var card: ProjectCard? { cards.indices.contains(index - 1) ? cards[index - 1] : nil }

    /// A card's sections: its folder, then the owner's note, then the AI's. True marks the AI's.
    /// The card's Kanban board is not a row: the tab below the card shows it.
    private func sections(of card: ProjectCard?) -> [(NoteSection, Bool)] {
        guard let card else { return [] }
        let project = [card.property("path").map { Resource(label: "Project folder", target: $0) }]
            .compactMap { $0 }.map { NoteSection.Line.resource($0, indent: 0) }
        return (project.isEmpty ? [] : [(NoteSection(title: "Project", lines: project), false)])
            + (card.human?.sections ?? []).map { ($0, false) } + (card.claude?.sections ?? []).map { ($0, true) }
    }

    /// The word for what makes a card, for its corner. The Today card is part of the app.
    func kind(of card: ProjectCard?) -> String {
        // The Today card shows the run of a job that has no card yet.
        guard let card else { return "Built in" + (running.map { name in cards.contains { $0.name == name } ? "" : "  ·  making \(name)…" } ?? "") }
        return card.kind(jobs: jobs).rawValue + (running == card.name ? "  ·  running…" : "")
    }

    /// The prompts and scripts that have no card yet: a job the owner or an AI session just added.
    var newJobs: [String] {
        var seen = Set<String>()
        return (scripts + jobs).filter { name in
            seen.insert(name.lowercased()).inserted && !cards.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }
    }

    /// Key R does something on this card: a prompt or a script makes it, or it is the Today card and a job has no card yet.
    func canRun(_ card: ProjectCard?) -> Bool {
        card.map { [.prompt, .script].contains($0.kind(jobs: jobs)) } ?? !newJobs.isEmpty
    }

    /// Key R. On a prompt card or a script card: makes that card again, now. On the Today card: makes the cards of the
    /// jobs that have none yet. The job script in the app does it, as each morning. A script takes seconds, a prompt
    /// can take minutes. One run at a time.
    func runCard() {
        guard canRun(card), running == nil else { return }
        guard let script = Bundle.main.url(forResource: "deck-jobs", withExtension: "sh") else {
            error = "No job script in the app. Build the app with scripts/make-app.sh."
            return
        }
        let vaults = vaults
        // Not over and over: a card waits some minutes after its last run. The card's file tells when a run
        // wrote it, the morning run too, and that still counts after the Deck starts again.
        func wait(_ name: String, _ kind: CardKind) -> Int {
            let file = vaults.claude.appendingPathComponent("Projects/\(name).md")
            let written = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return kind.minutesToWait(last: [written, runStarts[name]].compactMap { $0 }.max())
        }
        let names: [String]
        if let card {
            let minutes = wait(card.name, card.kind(jobs: jobs))
            guard minutes == 0 else {
                error = "\(card.name) is new. You can make it again in \(minutes) \(minutes == 1 ? "minute" : "minutes")."
                return
            }
            names = [card.name]
        } else {
            // A job that failed a short time ago waits too.
            names = newJobs.filter { wait($0, scripts.contains($0) ? .script : .prompt) == 0 }
            guard !names.isEmpty else {
                error = "The new cards were not made a short time ago. See ~/Library/Logs/ff-deck-jobs.log, then try again later."
                return
            }
        }
        for name in names { runStarts[name] = .now }
        error = nil
        // A prompt card can ask for today's calendar: the app gives it to the script in a file.
        let agendaFile = agenda.flatMap(writeAgendaFile)
        Task {
            var failed: [String] = []
            for name in names {
                running = name
                let status = await Task.detached { () -> Int32 in
                    let job = Process()
                    job.executableURL = script
                    job.arguments = [name]
                    job.environment = ProcessInfo.processInfo.environment
                        .merging(["FF_CLAUDE_VAULT": vaults.claude.path, "FF_HUMAN_VAULT": vaults.human.path,
                                  "FF_AGENDA": agendaFile?.path ?? ""]) { _, new in new }
                    // The same log as the morning run.
                    let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/ff-deck-jobs.log")
                    if !FileManager.default.fileExists(atPath: log.path) { FileManager.default.createFile(atPath: log.path, contents: nil) }
                    if let handle = try? FileHandle(forWritingTo: log) {
                        _ = try? handle.seekToEnd()
                        job.standardOutput = handle
                        job.standardError = handle
                    }
                    guard (try? job.run()) != nil else { return -1 }
                    job.waitUntilExit()
                    return job.terminationStatus
                }.value
                if status != 0 { failed.append(name) }
            }
            running = nil
            if let agendaFile { try? FileManager.default.removeItem(at: agendaFile) }
            if !failed.isEmpty { error = "Not made: \(failed.joined(separator: ", ")). See ~/Library/Logs/ff-deck-jobs.log" }
            reload()
        }
    }

    func groups(of card: ProjectCard?) -> [CardGroup] {
        var row = 0
        return sections(of: card).enumerated().map { id, section in
            let lines = section.0.lines.enumerated().map { id, line in
                guard case .resource = line else { return CardLine(id: id, line: line, row: nil) }
                defer { row += 1 }
                return CardLine(id: id, line: line, row: row)
            }
            return CardGroup(id: id, title: section.0.title, fromClaude: section.1, lines: lines)
        }
    }

    /// The middle card's resources as one list, for the arrow keys.
    var rows: [Resource] { sections(of: card).flatMap(\.0.resources) }

    /// Makes the vaults on the first run, then loads the cards.
    func setUp() async {
        let vaults = vaults
        do {
            // A broken projects.json stops here, so the import is not lost for good.
            _ = try await Task.detached { try VaultSetup.run(vaults, config: ConfigStore().load()) }.value
            // The Kanban boards moved from OpenPMTools' folder to the AI's vault. The first start after that moves the file.
            _ = try await Task.detached { try BoardsStore.migrate() }.value
            // Each of the owner's project notes gets an `id` line, one time, so its board stays with it through a rename.
            // A project list or a boards file that cannot be read stops this: a wrong id would cut a card from its board.
            _ = try await Task.detached {
                let projects = try ConfigStore().load().projects, own = try BoardsStore().load().ownProjects
                func same(_ project: String, _ note: String) -> Bool { VaultSetup.fileName(for: project).caseInsensitiveCompare(note) == .orderedSame }
                return try vaults.addIDs { name in projects.first { same($0.name, name) }?.id ?? own.first { same($0.name, name) }?.id }
            }.value
        } catch {
            self.error = "\(error)"
        }
        // The terminal app of the old project list becomes the Deck's own setting, one time.
        if Vaults.setting("terminal") == nil, Vaults.chosenFolder() != nil, let app = (try? ConfigStore().load())?.terminal {
            try? Vaults.set("terminal", to: app.rawValue)
        }
        reload()
    }

    /// Reads off the main thread: a Dropbox file can be online-only and slow.
    func reload() {
        Task { await loadAgenda() }
        let vaults = vaults
        Task {
            let (new, ids, file, pictures, themes, theme, jobs, scripts) = await Task.detached {
                let cards = vaults.loadCards()
                // A broken or missing project list only means no card finds its board by name.
                let config = (try? ConfigStore().load()) ?? Config()
                let ids = Dictionary(cards.compactMap { card in card.projectID(in: config).map { (card.name, $0) } }, uniquingKeysWith: { first, _ in first })
                // A boards file that cannot be read keeps the boards as they were.
                return (cards, ids, try? BoardsStore().load(), vaults.pictures(for: cards), vaults.themeNames(), vaults.currentTheme(), vaults.jobNames(), vaults.scriptNames())
            }.value
            today = Day.today()
            if let file, file != boardsFile { boardsFile = file }
            loadTrash()
            // A card that the old project list does not know can have a project of its own in the boards file, by its name.
            var known = ids
            for card in new where known[card.name] == nil {
                known[card.name] = boardsFile.ownProjects.first { VaultSetup.fileName(for: $0.name).caseInsensitiveCompare(card.name) == .orderedSame }?.id
            }
            if known != projectIDs { projectIDs = known }
            self.pictures = pictures
            if themes != self.themes { self.themes = themes }
            if theme != self.theme { self.theme = theme }
            if jobs != self.jobs { self.jobs = jobs }
            if scripts != self.scripts { self.scripts = scripts }
            if board == nil, !bigBoard { hideBoard() }
            if new != cards {
                let name = card?.name
                cards = new
                if let name, let i = new.firstIndex(where: { $0.name == name }) {
                    index = i + 1
                } else {
                    index = min(index, new.count)
                }
                row = min(row, max(rows.count - 1, 0))
            }
            loadArt()
            refreshGit()
        }
    }

    /// Makes `name` the current theme, for every card. Writes `Settings.md` in the AI's vault.
    func setTheme(_ name: String) {
        guard name != theme, themes.contains(name) else { return }
        do {
            try vaults.setTheme(name)
            theme = name
            reload()
        } catch {
            self.error = "\(error)"
        }
    }

    /// The theme after the current one, round the list.
    func nextTheme() {
        guard !themes.isEmpty else { return }
        setTheme(themes[((themes.firstIndex(of: theme ?? "") ?? -1) + 1) % themes.count])
    }

    /// Moves round the ring.
    func step(_ by: Int) {
        error = nil
        hideBoard()
        index = ((index + by) % count + count) % count
        row = 0
        refreshGit()
    }

    func move(_ by: Int) {
        guard !rows.isEmpty, !showsBoard else { return }
        row = min(max(row + by, 0), rows.count - 1)
    }

    /// A click on a side card brings it to the middle.
    func tap(_ i: Int) {
        if i != index { step(i - index) }
    }

    /// Opens the chosen row of the middle card.
    func activate() {
        error = nil
        guard rows.indices.contains(row) else { return }
        let resource = rows[row]
        let fromClaude = groups(of: card).first { $0.lines.contains { $0.row == row } }?.fromClaude ?? false
        open {
            switch resource.kind {
            case .repo: try Launcher.openTerminal(at: resource.location, app: Vaults.terminal(config: try? ConfigStore().load()))
            case .note: try Launcher.open(Vaults.obsidianURL(vault: vault(fromClaude), file: resource.location))
            default: try Launcher.open(resource.location)
            }
        }
    }

    func vault(_ fromClaude: Bool) -> URL { fromClaude ? vaults.claude : vaults.human }

    /// Opens a card's note in Obsidian: the owner's note when there is one, else the AI's.
    /// The Today card has no note, so it opens the AI's vault.
    func edit(_ card: ProjectCard?) {
        open {
            guard let card else { return try Launcher.open(Vaults.obsidianURL(vault: vaults.claude)) }
            try Launcher.open(Vaults.obsidianURL(vault: card.human != nil ? vaults.human : vaults.claude, file: "Projects/\(card.name)"))
        }
    }

    /// A link inside a card's text.
    func openLink(_ url: URL) {
        // "#id" is a heading on this card, not something to open.
        if url.scheme == nil, let id = url.fragment {
            anchor = id
            return
        }
        open { try Launcher.open(url.absoluteString) }
    }

    /// The overlay hides only when the thing did open; else the reason shows.
    private func open(_ action: () throws -> Void) {
        do {
            try action()
            hide()
        } catch {
            self.error = "\(error)"
        }
    }

    private func refreshGit() {
        for repo in rows where repo.kind == .repo {
            Task { git[repo.location] = await Task.detached { Git.status(at: repo.location) }.value }
        }
    }

    /// Decodes a card's picture again only when the file is new or changed.
    private func loadArt() {
        for card in cards {
            let url = pictures[card.name.lowercased()]
            let changed = url.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            let stamp = url.map { "\($0.path) \(changed ?? .distantPast)" } ?? ""
            guard artStamps[card.name] != stamp else { continue }
            artStamps[card.name] = stamp
            guard let url else {
                art[card.name] = nil
                continue
            }
            Task { art[card.name] = await Task.detached { await decodeArt(url) }.value }
        }
    }
}
