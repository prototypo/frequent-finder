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
    /// The title names a project card: its place in the card's one list of things to open. Return or a click
    /// goes to that card. Nil for every other group.
    var titleRow: Int?
    /// The project that the title names is paused.
    var titleIsPaused = false
    /// The group goes over the whole width of the card, above the others: the "Loose ends" of the repositories.
    var isWide = false
}

@MainActor @Observable
final class DeckModel {
    /// All cards: first the dynamic cards (a prompt, a script or an AI session makes them), then the owner's project cards.
    private(set) var cards: [ProjectCard] = []
    /// 0 is the Today card. Card `n` is `cards[n - 1]`.
    private(set) var index = 0
    /// What shows below the middle project card: its application card, or one of its apps. Nil when the cards show.
    /// It is one value, so two apps can never show at one time. See ApplicationCard.swift.
    var below: Below?
    /// The application card of each project card, by the card's name in lower case. `reload` reads them.
    private(set) var layouts: [String: ApplicationLayout] = [:]
    /// The project's window of each real app at a position, while the Deck and that app run. The key is the project's
    /// name and the app's name, in small letters, with "/" between. Only in memory: macOS gives a window no lasting
    /// name, so after the Deck starts again it makes a new window. See WindowCard.swift.
    @ObservationIgnored var heldWindows: [String: (pid: pid_t, window: AXUIElement)] = [:]
    /// The Deck is at work on a window card: it waits for an app or for a window. A second request does nothing.
    @ObservationIgnored var startsWindow = false
    /// The Deck is at work to show a window card again. A second request in that time does nothing.
    @ObservationIgnored var showsWindowAgain = false
    /// True puts the Deck's overlay on the level of normal windows, in front of them: it is then the background of a
    /// real window. False puts it on its own level again, above the menu bar, with the keys. The app delegate sets it.
    @ObservationIgnored var overlay: (_ behindWindow: Bool) -> Void = { _ in }
    /// True while the Deck's overlay is on the screen. The app delegate sets it.
    @ObservationIgnored var overlayShows: () -> Bool = { true }
    /// The frame of the screen where the Deck's overlay is, as AppKit gives it. The app delegate sets it.
    @ObservationIgnored var screenFrame: () -> CGRect = { NSScreen.screens.first?.frame ?? .zero }
    /// The terminal of the middle card's project shows. See TerminalView.swift.
    var showsTerminal: Bool { below == .app(.terminal) }
    /// The terminal tabs of each project card that has a terminal now, by the card's name, in the order of their numbers.
    var terminals: [String: [TerminalSession]] = [:]
    /// The place of the tab that shows, for each of those cards.
    var terminalTab: [String: Int] = [:]
    /// The loaded pages of the web cards' tabs, by card name and address. See WebCard.swift.
    var webPages: [String: WebPage] = [:]
    /// The place of the tab that shows, for each web card, by card name.
    var webTabChoice: [String: Int] = [:]
    /// The keys go to the web page that shows, not to the Deck.
    var pageHasKeys = false
    /// The web links of project cards that the owner opened in the Deck, as tabs, by card name. See WebCard.swift.
    var linkTabs: [String: [WebTab]] = [:]
    /// The link card of the middle project shows.
    var showsLinks: Bool { below == .app(.web) }
    /// The rows of the middle card that the owner marked with Space, for key W: what each row opens.
    var markedLinks: Set<String> = []
    /// What is chosen in the Lightbox. Nil when the Lightbox is not open. See LightboxView.swift.
    var lightbox: LightboxChoice?
    /// The card that was in the middle of the other level when the owner left it. See `level(of:)`.
    private(set) var otherIndex = 0
    /// The chosen row of what shows: of the application card when it shows, else of the middle card. Each keeps
    /// its own, so the middle card has its row again when the owner comes back up.
    var row: Int {
        get { below == .card ? applicationRow : cardRow }
        set { if below == .card { applicationRow = newValue } else { cardRow = newValue } }
    }
    private var cardRow = 0
    private var applicationRow = 0
    private(set) var git: [String: GitStatus] = [:]
    /// The git state of every project's repositories was read at least one time. See `looseEnds`.
    private(set) var looseEndsChecked = false
    /// Pictures from the AI's vault, by card name.
    private(set) var art: [String: CGImage] = [:]
    /// The Kanban boards file, and each card's project id in the old project list, by card name. See DeckBoard.swift.
    var boardsFile = BoardsFile()
    var projectIDs: [String: UUID] = [:]
    /// The owner's projects, read from their notes with the cards. The boards belong to these projects.
    var projectList = Config()
    /// A board shows in place of the cards: the Big Board, or the middle project's own board.
    var showsBoard: Bool { bigBoard || below == .app(.board) }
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
    /// The Big Board was opened from a project's board: the id of the task that was chosen there, or "" for none.
    /// Nil when it was opened from a card.
    var boardUnderBig: String?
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
    /// Tomorrow's events, for the first card.
    var tomorrow: [AgendaItem]?
    @ObservationIgnored let calendars = EKEventStore()
    /// The names of all themes, and the current one. A theme gives each card its picture; see `Vaults.themePictures`.
    private(set) var themes: [String] = []
    /// The theme of the project cards, and the theme of the top level. They are the same with one theme for all cards.
    private(set) var projectsTheme: String?
    private(set) var cardsTheme: String?
    /// The settings ask for two themes: one for the top level, one for the project cards. See `Vaults.usesTwoThemes`.
    private(set) var twoThemes = false
    /// The theme of the level that shows. The Theme menu and key T change this one.
    var theme: String? { onProjects ? projectsTheme : cardsTheme }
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

    // The Deck has three levels. The top one has the Today card and the dynamic cards. The project cards are one
    // level down, and each project's Kanban board is below its card. Left and right stay on one level.

    /// The place of the first project card. The Today card and the dynamic cards are before it.
    var firstProject: Int { 1 + (cards.firstIndex(where: \.isProject) ?? cards.count) }
    /// The middle card is a project card.
    var onProjects: Bool { index >= firstProject }
    /// The places of the cards on the level of card `i`.
    func level(of i: Int) -> Range<Int> { i >= firstProject ? firstProject..<count : 0..<firstProject }
    /// The middle card of the level of card `i`: the middle card itself, or where the owner left the other level.
    func middle(ofLevelOf i: Int) -> Int {
        let places = level(of: i)
        return places.contains(index) ? index : min(max(otherIndex, places.lowerBound), places.upperBound - 1)
    }

    /// A card's sections: its folder, then the owner's note, then the AI's. True marks the AI's.
    /// The card's Kanban board is not a row: the tab below the card shows it.
    private func sections(of card: ProjectCard?) -> [(NoteSection, Bool)] {
        guard let card else { return [] }
        let project = [card.property("path").map { Resource(label: "Project folder", target: $0) }]
            .compactMap { $0 }.map { NoteSection.Line.resource($0, indent: 0) }
        var all: [(NoteSection, Bool)] = []
        if showsLooseEnds(card) { all.append((NoteSection(title: "Loose ends", lines: looseEnds.map { .resource($0, indent: 0) }), false)) }
        if !project.isEmpty { all.append((NoteSection(title: "Project", lines: project), false)) }
        return all + (card.human?.sections ?? []).map { ($0, false) } + (card.claude?.sections ?? []).map { ($0, true) }
    }

    // MARK: Loose ends

    /// A card with the property `repos: open` shows, at its top, the repositories of all projects that have open work.
    /// The Deck reads their git state itself, so the list is true now, and no prompt has a part in it.
    func showsLooseEnds(_ card: ProjectCard?) -> Bool { card?.property("repos") == "open" }

    /// Every repository on a project card, with its project: the project folder, and the things in its note that
    /// are repositories. A project folder that is no repository gets no git state, so it never shows.
    private var projectRepos: [(project: String, path: String)] {
        var seen = Set<String>(), repos: [(project: String, path: String)] = []
        for card in cards where card.isProject {
            var paths: [String] = []
            if let folder = card.property("path") { paths.append((folder as NSString).expandingTildeInPath) }
            for note in [card.human, card.claude] {
                paths += (note?.sections ?? []).flatMap(\.resources).filter { $0.kind == .repo }.map(\.location)
            }
            for path in paths where seen.insert(path).inserted { repos.append((card.name, path)) }
        }
        return repos
    }

    /// The repositories with changed files, or with commits that are not pushed. The small line is the project.
    private var looseEnds: [Resource] {
        projectRepos.compactMap { project, path in
            guard let status = git[path], status.isDirty || status.ahead > 0 else { return nil }
            var resource = Resource(label: (path as NSString).lastPathComponent, target: path)
            resource.detail = project
            return resource
        }
    }

    /// Reads the git state of every project's repositories, off the main thread, and takes it all in at one time.
    private func refreshLooseEnds() {
        let paths = projectRepos.map(\.path)
        Task {
            let states = await Task.detached {
                Dictionary(paths.compactMap { path in Git.isRepository(at: path) ? Git.status(at: path).map { (path, $0) } : nil }, uniquingKeysWith: { first, _ in first })
            }.value
            // The list above the chosen row can get longer or shorter: the same row stays chosen.
            let before = showsLooseEnds(card) ? looseEnds.count : 0
            git.merge(states) { _, new in new }
            looseEndsChecked = true
            let after = showsLooseEnds(card) ? looseEnds.count : 0
            cardRow = min(max(cardRow + after - before, 0), max(cardRows.count - 1, 0))
        }
    }

    // MARK: Tasks on a prompt card

    /// The id of the task that a row of a prompt card links to. Nil for every other row.
    static func taskID(of resource: Resource) -> String? {
        resource.location.hasPrefix("deck://task/") ? String(resource.location.dropFirst("deck://task/".count)) : nil
    }

    /// True when the task is open on a board now. A card is made at one time, and a task can be finished after that.
    /// With no boards read yet, nothing is known, and every task counts as open.
    func isOpenTask(_ id: String) -> Bool {
        boardsFile.boards.isEmpty || boardsFile.boards.contains { $0.columns.dropLast().contains { $0.tasks.contains { $0.id == id } } }
    }

    /// The card shows a task that is finished, deleted or moved to Done: the card is out of date.
    func hasFinishedTasks(_ card: ProjectCard) -> Bool {
        sections(of: card).flatMap(\.0.resources).compactMap(Self.taskID).contains { !isOpenTask($0) }
    }

    /// Makes the middle card again when it is a prompt card that shows a finished task. No message when it must wait.
    func refreshIfStale() {
        guard let card, running == nil, lightbox == nil, !showsBoard, card.kind(jobs: jobs) == .prompt, hasFinishedTasks(card) else { return }
        runCard(auto: true)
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
    /// `auto` is a run that the Deck starts itself, for a card that is out of date: it shows no message when it must wait.
    func runCard(auto: Bool = false) {
        guard canRun(card), running == nil else { return }
        guard let script = Bundle.main.url(forResource: "deck-jobs", withExtension: "sh") else {
            error = "No job script in the app. Build the app with scripts/make-app.sh."
            return
        }
        let vaults = vaults
        // Not over and over: a card waits some minutes after its last run. The card's file tells when a run
        // wrote it, the morning run too, and that still counts after the Deck starts again.
        func wait(_ name: String, _ kind: CardKind, gap: TimeInterval? = nil) -> Int {
            let file = vaults.claude.appendingPathComponent("Projects/\(name).md")
            let written = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return kind.minutesToWait(last: [written, runStarts[name]].compactMap { $0 }.max(), gap: gap)
        }
        let names: [String]
        if let card {
            // A card that shows a finished task is out of date, so it may run sooner.
            let minutes = wait(card.name, card.kind(jobs: jobs), gap: hasFinishedTasks(card) ? CardKind.staleGap : nil)
            guard minutes == 0 else {
                if !auto { error = "\(card.name) is new. You can make it again in \(minutes) \(minutes == 1 ? "minute" : "minutes")." }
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

    func groups(of card: ProjectCard?) -> [CardGroup] { groups(sections(of: card), of: card) }

    /// The text of the middle project's application card, as groups. All of it is the owner's.
    var applicationGroups: [CardGroup] { groups(layout(of: card).sections.map { ($0, false) }, of: nil) }

    /// The application card of a project card. The Deck's own layout until the files are read.
    func layout(of card: ProjectCard?) -> ApplicationLayout { card.flatMap { layouts[$0.name.lowercased()] } ?? ApplicationLayout() }

    private func groups(_ sections: [(NoteSection, Bool)], of card: ProjectCard?) -> [CardGroup] {
        var row = 0
        return sections.enumerated().map { id, section in
            let project = projectCard(named: section.0.title, from: card)
            let titleRow = project.map { _ in row }
            if project != nil { row += 1 }
            let lines = section.0.lines.enumerated().map { id, line in
                guard case .resource = line else { return CardLine(id: id, line: line, row: nil) }
                defer { row += 1 }
                return CardLine(id: id, line: line, row: row)
            }
            return CardGroup(id: id, title: section.0.title, fromClaude: section.1, lines: lines, titleRow: titleRow,
                             titleIsPaused: project?.property("status") == "paused", isWide: id == 0 && showsLooseEnds(card))
        }
    }

    /// The project card that a group's title names, on a card that is not a project card itself: a group of
    /// "What Changed This Week", for example. Its title is then a link to that project's card.
    func projectCard(named title: String, from card: ProjectCard?) -> ProjectCard? {
        guard let card, !card.isProject, !title.isEmpty else { return nil }
        return cards.first { $0.isProject && $0.name.caseInsensitiveCompare(title) == .orderedSame }
    }

    /// The middle card's things to open as one list, for the arrow keys: each group's title when it is a link to a
    /// project card, then the group's rows.
    var rows: [Resource] { below == .card ? layout(of: card).sections.flatMap(\.resources) : cardRows }

    /// The middle card's own rows, also while its application card shows.
    var cardRows: [Resource] {
        sections(of: card).flatMap { section in
            (projectCard(named: section.0.title, from: card).map { [Resource(label: $0.name, target: "deck://card/\($0.name)")] } ?? []) + section.0.resources
        }
    }

    /// Makes the vaults on the first run, then loads the cards.
    func setUp() async {
        let vaults = vaults
        do {
            // On a Mac with an old project list and no vaults yet, the list's projects become the first notes.
            // A broken projects.json stops here, so the import is not lost for good.
            _ = try await Task.detached { try VaultSetup.run(vaults, config: ConfigStore().load()) }.value
            // The Kanban boards moved from OpenPMTools' folder to the AI's vault. The first start after that moves the file.
            _ = try await Task.detached { try BoardsStore.migrate() }.value
            // Each of the owner's project notes gets an `id` line, one time, so its board stays with it through a rename.
            // An old project list or a boards file that cannot be read stops this: a wrong id would cut a card from its board.
            _ = try await Task.detached {
                let projects = try ConfigStore().load().projects, own = try BoardsStore().load().ownProjects
                func same(_ project: String, _ note: String) -> Bool { VaultSetup.fileName(for: project).caseInsensitiveCompare(note) == .orderedSame }
                return try vaults.addIDs { name in projects.first { same($0.name, name) }?.id ?? own.first { same($0.name, name) }?.id }
            }.value
        } catch {
            self.error = "\(error)"
        }
        // The notes are the project list now. The old list file goes out of use, one time, and keeps a new name.
        ConfigStore.retireOldList(vaults: vaults)
        reload()
    }

    /// Reads off the main thread: a Dropbox file can be online-only and slow.
    func reload() {
        Task { await loadAgenda() }
        let vaults = vaults
        Task {
            let (new, ids, file, pictures, themes, theme, jobs, scripts, cardsTheme, twoThemes, list, layouts) = await Task.detached {
                // The dynamic cards first, then the project cards: two levels, each in its own order.
                let loaded = vaults.loadCards()
                let cards = loaded.filter { !$0.isProject } + loaded.filter(\.isProject)
                // The project list is the owner's notes.
                let config = Config(projects: vaults.projects())
                let ids = Dictionary(cards.compactMap { card in card.projectID(in: config).map { (card.name, $0) } }, uniquingKeysWith: { first, _ in first })
                // A boards file that cannot be read keeps the boards as they were.
                // Each project's application card, from the owner's vault only.
                let layouts = Dictionary(cards.filter(\.isProject).map { ($0.name.lowercased(), vaults.applicationLayout(for: $0.name)) }, uniquingKeysWith: { first, _ in first })
                return (cards, ids, try? BoardsStore().load(), vaults.pictures(for: cards), vaults.themeNames(), vaults.currentTheme(), vaults.jobNames(), vaults.scriptNames(),
                        vaults.currentTheme(top: true), vaults.usesTwoThemes(), config, layouts)
            }.value
            today = Day.today()
            if list != projectList { projectList = list }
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
            if theme != projectsTheme { projectsTheme = theme }
            if cardsTheme != self.cardsTheme { self.cardsTheme = cardsTheme }
            if twoThemes != self.twoThemes { self.twoThemes = twoThemes }
            if jobs != self.jobs { self.jobs = jobs }
            if scripts != self.scripts { self.scripts = scripts }
            if layouts != self.layouts { self.layouts = layouts }
            forgetWindowsWithNoPosition()
            if board == nil, !bigBoard {
                hideBoard()
                // The board that showed is gone: `pmt` deleted it, or the other Mac did.
                if below == .app(.board) { below = .card }
            }
            if new != cards {
                let name = card?.name
                let place = name.flatMap { name in new.firstIndex { $0.name == name } }
                // The project whose application card or app shows is gone, or is no project now: the cards show.
                // First, while the middle card is still that project, its app gives the keys back.
                if below != nil, place.map({ new[$0].isProject }) != true {
                    settle()
                    below = nil
                }
                cards = new
                index = place.map { $0 + 1 } ?? min(index, new.count)
                cardRow = min(cardRow, max(cardRows.count - 1, 0))
            }
            applicationRow = min(applicationRow, max(layout(of: card).sections.flatMap(\.resources).count - 1, 0))
            loadArt()
            refreshGit()
            // A task that was finished on a board, or with `pmt`, while its prompt card shows.
            refreshIfStale()
            // The middle card can be a web card whose note is new or has a new address.
            loadWebPage()
        }
    }

    /// Makes `name` the theme of the level that shows, or of every card when the settings ask for one theme.
    /// Writes `Settings.md` in the AI's vault.
    func setTheme(_ name: String) {
        guard name != theme, themes.contains(name) else { return }
        do {
            try vaults.setTheme(name, top: !onProjects)
            if onProjects || !twoThemes { projectsTheme = name }
            if !onProjects || !twoThemes { cardsTheme = name }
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

    /// Moves round the ring of the middle card's level.
    func step(_ by: Int) {
        let places = level(of: index)
        go(to: places.lowerBound + ((index - places.lowerBound + by) % places.count + places.count) % places.count)
    }

    /// Puts card `i` in the middle, on any level.
    func go(to i: Int) {
        guard (0..<count).contains(i) else { return }
        error = nil
        settle()
        below = nil
        markedLinks = []
        applicationRow = 0
        if level(of: i) != level(of: index) { otherIndex = index }
        index = i
        // The first chosen row is the card's own first row. The "Loose ends" above it are chosen only when the
        // owner goes up to them, so no repository looks special.
        row = min(showsLooseEnds(card) ? looseEnds.count : 0, max(rows.count - 1, 0))
        refreshGit()
        refreshIfStale()
        loadWebPage()
    }

    /// Shift-down on the top level, shift-up on the project level: goes to the other level, to the card that was in
    /// its middle before.
    func switchLevel() {
        let places = onProjects ? 0..<firstProject : firstProject..<count
        guard !places.isEmpty else { return }
        go(to: min(max(otherIndex, places.lowerBound), places.upperBound - 1))
    }

    func move(_ by: Int) {
        guard !rows.isEmpty, !showsBoard else { return }
        row = min(max(row + by, 0), rows.count - 1)
    }

    /// A click on a side card brings it to the middle.
    func tap(_ i: Int) {
        if i != index { go(to: i) }
    }

    /// Opens the chosen row of the middle card: Return. With `inTerminal`, Shift-Return: a row that is on the disk
    /// opens in a terminal, as its terminal button does; any other row opens as with Return.
    func activate(inTerminal: Bool = false) {
        error = nil
        // On a web card, Return gives the keys to the page.
        if card?.kind(jobs: jobs) == .web { return usePage() }
        guard rows.indices.contains(row) else { return }
        let resource = rows[row]
        // A link to a task in the Deck, on a prompt card: it shows the task on its board. Nothing outside the Deck opens.
        if let task = Self.taskID(of: resource) { return openTask(task) }
        // A group title that names a project: goes to that project's card.
        if resource.location.hasPrefix("deck://card/") {
            let name = String(resource.location.dropFirst("deck://card/".count))
            if let i = cards.firstIndex(where: { $0.name == name }) { go(to: i + 1) }
            return
        }
        if inTerminal, resource.folder != nil { return openPlace(resource, .terminal) }
        // The application card is the owner's. On a card, a row can be from the AI's note.
        let fromClaude = below == .card ? false : groups(of: card).first { $0.lines.contains { $0.row == row } }?.fromClaude ?? false
        // What `open` gets: the path of a folder or a file, the address of a note in Obsidian, the address of a link.
        // macOS opens a folder or a repository in Finder, and a file in its default app.
        let item = resource.kind == .note ? Vaults.obsidianURL(vault: vault(fromClaude), file: resource.location) : resource.location
        // Outside the Deck, as before the Deck had positions: the item opens and the Deck hides.
        let outside = { [self] in open { try Launcher.open(item) } }
        // The owner's rule: an item opens in the project's position for the app that opens it, if the project has one.
        switch target(of: resource) {
        case .webCard: openTabs([resource])
        case .window(let app): showWindow(app, opening: item, else: outside)
        case .outside: outside()
        }
    }

    /// The bundle ID of the app that opens a row: Obsidian for a note, else the app that macOS opens the folder, the
    /// file or the link with. Nil when no app opens it.
    func openerID(of resource: Resource) -> String? {
        switch resource.kind {
        case .note: return "md.obsidian"
        default:
            // A location is an address with a scheme, or a path on the disk.
            let url = URL(string: resource.location).flatMap { $0.scheme == nil ? nil : $0 } ?? URL(fileURLWithPath: resource.location)
            return NSWorkspace.shared.urlForApplication(toOpen: url).flatMap { Bundle(url: $0)?.bundleIdentifier }
        }
    }

    /// The two buttons of a row that is on the disk.
    enum Place { case finder, terminal }

    /// A button of a row that is on the disk: its folder in Finder, or a terminal there. For a file, Finder shows
    /// the file in its folder, and the terminal opens at that folder. The owner's rule for rows is the rule here:
    /// the place opens in the project's window of Finder or of the terminal app, if a position holds that app.
    func openPlace(_ resource: Resource, _ place: Place) {
        guard let folder = resource.folder else { return }
        error = nil
        let terminal = Vaults.terminal(config: nil)
        let outside = { [self] in
            open {
                switch place {
                case .terminal: try Launcher.openTerminal(at: folder, app: terminal)
                case .finder: if resource.kind == .file { try Launcher.open("-R", resource.location) } else { try Launcher.open(folder) }
                }
            }
        }
        guard let card, card.isProject else { return outside() }
        let opener = place == .finder ? "com.apple.finder" : terminal.bundleID
        // ponytail: in the project's Finder window, a file's folder shows and the file is not chosen. `open -R` makes a window of its own.
        if case .window(let app) = layout(of: card).target(openerID: opener, isWebLink: false, bundleID: { RealApps.bundleID(named: $0) }) {
            showWindow(app, opening: folder, else: outside)
        } else {
            outside()
        }
    }

    /// Puts a group of a card on the clipboard as plain text: its title and its lines, as the card shows them.
    func copy(_ group: CardGroup) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(NoteSection(title: group.title, lines: group.lines.map(\.line)).plainText, forType: .string)
    }

    /// Where a row of the middle card opens, or a link in its text. A card that is no project card has no
    /// positions: its items open outside the Deck, as before.
    func target(of resource: Resource) -> RowTarget {
        guard let card, card.isProject else { return .outside }
        return layout(of: card).target(openerID: openerID(of: resource), isWebLink: Self.isWebLink(resource)) { RealApps.bundleID(named: $0) }
    }

    /// Shows an open task on its project's board, with the task chosen.
    func openTask(_ id: String) {
        guard let board = boardsFile.boards.first(where: { $0.columns.dropLast().contains { $0.tasks.contains { $0.id == id } } }) else {
            error = "This task is not open on a board now. It is finished, deleted or moved."
            return
        }
        guard let name = projectIDs.first(where: { $0.value == board.project })?.key,
              let i = cards.firstIndex(where: { $0.name == name }) else {
            error = "The project of this task has no card in the Deck."
            return
        }
        go(to: i + 1)
        showBoard()
        taskSelection = id
    }

    func vault(_ fromClaude: Bool) -> URL { fromClaude ? vaults.claude : vaults.human }

    /// Opens a card's note in Obsidian: the owner's note when there is one, else the AI's.
    /// The Today card has no note, so it opens the AI's vault.
    func edit(_ card: ProjectCard?) {
        open {
            guard let card else { return try Launcher.open(Vaults.obsidianURL(vault: vaults.claude)) }
            try Launcher.open(Vaults.obsidianURL(vault: card.human != nil ? vaults.human : vaults.claude, file: "\(card.isWeb ? "Web" : "Projects")/\(card.noteName ?? card.name)"))
        }
    }

    /// Key E on the application card: opens the file that makes it, in Obsidian. That is the project's own file,
    /// else the default file. The Deck makes no file: with none, it says where one goes.
    func editApplications() {
        guard let card else { return }
        guard let file = layout(of: card).file else {
            error = "\(card.name) has no application file. Make `Applications/\(VaultSetup.fileName(for: card.name)).md` or `Applications/Default.md` in your vault."
            return
        }
        open { try Launcher.open(Vaults.obsidianURL(vault: vaults.human, file: file)) }
    }

    /// A link inside a card's text.
    func openLink(_ url: URL) {
        // "#id" is a heading on this card, not something to open.
        if url.scheme == nil, let id = url.fragment {
            anchor = id
            return
        }
        let link = Resource(label: url.absoluteString, target: url.absoluteString)
        let outside = { [self] in open { try Launcher.open(url.absoluteString) } }
        switch target(of: link) {
        case .webCard: openTabs([link])
        case .window(let app): showWindow(app, opening: url.absoluteString, else: outside)
        case .outside: outside()
        }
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
        if showsLooseEnds(card) { refreshLooseEnds() }
        for repo in rows where repo.kind == .repo {
            Task { git[repo.location] = await Task.detached { Git.status(at: repo.location) }.value }
        }
    }

    /// Decodes a card's picture again only when the file is new or changed.
    private func loadArt() {
        // "" is the Today card: it has the theme's picture too, and no note can have that name.
        for name in [""] + cards.map(\.name) {
            let url = pictures[name.lowercased()]
            let changed = url.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            let stamp = url.map { "\($0.path) \(changed ?? .distantPast)" } ?? ""
            guard artStamps[name] != stamp else { continue }
            artStamps[name] = stamp
            guard let url else {
                art[name] = nil
                continue
            }
            Task { art[name] = await Task.detached { await decodeArt(url) }.value }
        }
    }
}
