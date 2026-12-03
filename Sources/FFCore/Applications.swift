import Foundation

/// An app that a position below a project card can hold: one of the Deck's own three, or a real app of the Mac.
public enum DeckApp: Hashable, Sendable {
    /// The project's Kanban board.
    case board
    /// The project's terminal.
    case terminal
    /// The web card of the project's links.
    case web
    /// A real app: an app on the Mac that is not a part of the Deck. By the name that the owner wrote, such as "Safari".
    case real(String)

    /// The Deck's own apps, in the order of the Lightbox.
    public static let own: [DeckApp] = [.board, .terminal, .web]

    /// From a word of an application file. Nil for `none` and for an empty word. The words of the Deck's own apps
    /// win, in any letter case: `Terminal` is the Deck's terminal card. Every other word is the name of a real app.
    public init?(word: String) {
        let word = word.trimmingCharacters(in: .whitespaces)
        switch word.lowercased() {
        case "", "none": return nil
        case "board": self = .board
        case "terminal": self = .terminal
        case "web": self = .web
        default: self = .real(word)
        }
    }

    public var isReal: Bool {
        if case .real = self { true } else { false }
    }

    /// The app's word in an application file. For a real app, its name as the owner wrote it.
    public var word: String {
        switch self {
        case .board: "board"
        case .terminal: "terminal"
        case .web: "web"
        case .real(let name): name
        }
    }

    /// Letter case does not count in the name of a real app: `Safari` and `safari` are one app.
    private var key: String {
        if case .real(let name) = self { "real " + name.lowercased() } else { word }
    }

    public static func == (one: DeckApp, other: DeckApp) -> Bool { one.key == other.key }
    public func hash(into hasher: inout Hasher) { hasher.combine(key) }
}

/// A position round a project's application card. The raw value is its property in an application file.
/// The order of the cases settles a clash, and it is the order of the apps in the Lightbox.
public enum AppPosition: String, CaseIterable, Sendable {
    case left, down, right
}

/// What shows below a project card: its application card, or one app.
public enum Below: Equatable, Sendable {
    case card
    case app(DeckApp)
}

/// A Shift-arrow.
public enum BelowMove: Sendable {
    case up, left, right, down
}

extension BelowMove {
    /// True when a web page that has the keys gives this Shift-arrow to the Deck, because it is a move from that
    /// place. Shift-up from a project's web card goes to the application card. Shift-down from a web card of the
    /// top level goes to the project cards. A Shift-arrow that is no move stays with the page.
    public func leavesPage(below: Below?, onProjects: Bool) -> Bool {
        switch self {
        case .up: below == .app(.web)
        case .down: below == nil && !onProjects
        case .left, .right: false
        }
    }
}

/// Where an item of a project opens: a row of its card, or a link in the card's text.
public enum RowTarget: Equatable, Sendable {
    /// In the project's window of this real app, at the app's position.
    case window(DeckApp)
    /// As a tab of the project's web card.
    case webCard
    /// The Deck hides and macOS opens it, as before there were positions.
    case outside
}

/// Drops the repeats of a held key after that key moved the owner to a new place below a project card.
/// Without it, a held Shift-arrow runs on into the app that it shows: on the board it then moves a task.
public struct RepeatGate: Sendable {
    private var isClosed = false

    public init() {}

    /// True when this key press must be dropped. A press that is no repeat opens the gate again.
    public mutating func drops(isRepeat: Bool) -> Bool {
        if !isRepeat { isClosed = false }
        return isRepeat && isClosed
    }

    /// A key press moved the owner to a new place: the repeats of that key are dropped.
    public mutating func placeChanged() { isClosed = true }
}

/// What a project's application card has: the app of each position, and the card's text.
/// The owner writes it in `Applications/<Project name>.md` of their vault; `Applications/Default.md` is for the
/// projects with no file of their own.
public struct ApplicationLayout: Equatable, Sendable {
    /// A position that is not here is empty.
    public var apps: [AppPosition: DeckApp]
    /// The card's text, as the groups of a note.
    public var sections: [NoteSection]
    /// What the card must tell the owner: an app that is not on this Mac, an app in two positions, a file it cannot read.
    public var messages: [String]
    /// The file that key E opens, as a place in the owner's vault without `.md`. Nil when no file is there.
    public var file: String?
    /// The file whose properties set the positions, as `file`. Nil when the positions are the Deck's own.
    public var setBy: String?

    /// The Deck's own layout, for a vault where no file sets the positions.
    public static let standard: [AppPosition: DeckApp] = [.left: .board, .right: .web, .down: .terminal]

    public init(apps: [AppPosition: DeckApp] = ApplicationLayout.standard, sections: [NoteSection] = [], messages: [String] = [], file: String? = nil,
                setBy: String? = nil) {
        self.apps = apps
        self.sections = sections
        self.messages = messages
        self.file = file
        self.setBy = setBy
    }

    /// From the texts of the project's file and of the default file. `file` is as the property above.
    /// - The text and `file` are the project's file's when it has one, else the default file's.
    /// - The three positions come from one file, as a set: the first of the two that has one or more of the
    ///   properties `left`, `right` and `down`. With none, they are the Deck's own. In that file, a property that
    ///   is not there makes its position empty, as the word `none` does.
    /// - A word that is no app of the Deck is the name of a real app. `isOnThisMac` says if this Mac has an app
    ///   with that name: the owner's vault is on more than one Mac. `<position> window` says how a real app gets
    ///   its window. The one word is `own`, which it also is when the property is not there.
    public init(project: (file: String, markdown: String)?, standard: (file: String, markdown: String)?,
                isOnThisMac: (String) -> Bool = { _ in true }) {
        let sources = [project, standard].compactMap { $0 }.map { (file: $0.file, note: ProjectNote(markdown: $0.markdown)) }
        self.init(sections: sources.first?.note.sections ?? [], file: sources.first?.file)
        guard let source = sources.first(where: { source in AppPosition.allCases.contains { source.note.properties[$0.rawValue] != nil } }) else { return }
        apps = [:]
        setBy = source.file
        for position in AppPosition.allCases {
            guard let word = source.note.properties[position.rawValue], let app = DeckApp(word: word) else { continue }
            if case .real(let name) = app {
                guard isOnThisMac(name) else {
                    messages.append("\(source.file).md: no app with the name “\(name)” is on this Mac, so `\(position.rawValue)` is empty. "
                        + "The words for the Deck's own apps are board, terminal, web and none.")
                    continue
                }
                if let kind = source.note.properties["\(position.rawValue) window"], kind.lowercased() != "own" {
                    messages.append("\(source.file).md: “\(kind)” is not a word for `\(position.rawValue) window`. The word is own. `\(position.rawValue)` is empty.")
                    continue
                }
            }
            if let first = self.position(of: app) {
                // An app can be in one position only: the first one counts.
                messages.append("\(source.file).md: \(app.word) is in two positions. It stays at `\(first.rawValue)`, and `\(position.rawValue)` is empty.")
                continue
            }
            apps[position] = app
        }
    }

    public func position(of app: DeckApp) -> AppPosition? {
        AppPosition.allCases.first { apps[$0] == app }
    }

    /// The apps with a position in the order left, down, right; then the Deck's own apps with none, in the order
    /// board, terminal, web.
    /// An app with no position can still show: key W, a task link and the search open one.
    public var ordered: [DeckApp] {
        AppPosition.allCases.compactMap { apps[$0] } + DeckApp.own.filter { position(of: $0) == nil }
    }

    /// Where an item opens. The owner's rule: in the project's position for the app that opens it, if and only if
    /// the project has such a position.
    /// - `openerID`: the bundle ID of the app that opens the item. Nil when no app does.
    /// - `bundleID`: the bundle ID of a real app, from its name in the file.
    /// A real app at a position comes first. Then the web card, for a web link, but only when a file sets the
    /// positions: with the Deck's own layout, a link opens in the outside browser, as it did before.
    public func target(openerID: String?, isWebLink: Bool, bundleID: (String) -> String?) -> RowTarget {
        if let openerID {
            for app in AppPosition.allCases.compactMap({ apps[$0] }) {
                if case .real(let name) = app, bundleID(name)?.lowercased() == openerID.lowercased() { return .window(app) }
            }
        }
        return isWebLink && setBy != nil && position(of: .web) != nil ? .webCard : .outside
    }

    /// The place after a Shift-arrow. Nil is the project card. The same place when the key does nothing.
    /// An app connects only to the application card, so the way to an app and the way back are the same.
    public func place(after move: BelowMove, from place: Below?) -> Below? {
        switch (place, move) {
        case (nil, .down): return .card
        case (nil, _): return nil
        case (.card, .up): return nil
        case (.card, .left): return apps[.left].map(Below.app) ?? .card
        case (.card, .right): return apps[.right].map(Below.app) ?? .card
        case (.card, .down): return apps[.down].map(Below.app) ?? .card
        case (.app, .up): return .card
        case (.app, _): return place
        }
    }
}

extension Vaults {
    /// The application card of a project, from `Applications/` of the owner's vault. The AI's vault is never read
    /// for this: an AI session must not decide what runs. A project's file has the project's name, by the rule
    /// for the project notes, and letter case does not count. A file that is there but cannot be read counts as
    /// not there, and the card says so. Reads files, so call off the main thread.
    public func applicationLayout(for project: String, isOnThisMac: (String) -> Bool = { RealApps.url(named: $0) != nil }) -> ApplicationLayout {
        let folder = human.appendingPathComponent("Applications")
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "md" }
        var unread: [String] = []
        func source(_ name: String) -> (file: String, markdown: String)? {
            guard let file = files.first(where: { $0.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
            let place = "Applications/" + file.deletingPathExtension().lastPathComponent
            guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                // A project with the name "Default" reads the same file two times: one message.
                let message = "\(place).md could not be read."
                if !unread.contains(message) { unread.append(message) }
                return nil
            }
            return (place, text)
        }
        var layout = ApplicationLayout(project: source(VaultSetup.fileName(for: project)), standard: source("Default"), isOnThisMac: isOnThisMac)
        layout.messages = unread + layout.messages
        return layout
    }
}
