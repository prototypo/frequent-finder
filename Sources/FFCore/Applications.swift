import Foundation

/// An app that a position below a project card can hold. The raw value is its word in an application file.
public enum DeckApp: String, CaseIterable, Sendable {
    /// The project's Kanban board.
    case board
    /// The project's terminal.
    case terminal
    /// The web card of the project's links.
    case web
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
    /// What the card must tell the owner: a word the Deck does not know, an app in two positions, a file it cannot read.
    public var messages: [String]
    /// The file that key E opens, as a place in the owner's vault without `.md`. Nil when no file is there.
    public var file: String?

    /// The Deck's own layout, for a vault where no file sets the positions.
    public static let standard: [AppPosition: DeckApp] = [.left: .board, .right: .web, .down: .terminal]

    public init(apps: [AppPosition: DeckApp] = ApplicationLayout.standard, sections: [NoteSection] = [], messages: [String] = [], file: String? = nil) {
        self.apps = apps
        self.sections = sections
        self.messages = messages
        self.file = file
    }

    /// From the texts of the project's file and of the default file. `file` is as the property above.
    /// - The text and `file` are the project's file's when it has one, else the default file's.
    /// - The three positions come from one file, as a set: the first of the two that has one or more of the
    ///   properties `left`, `right` and `down`. With none, they are the Deck's own. In that file, a property that
    ///   is not there makes its position empty, as the word `none` does.
    public init(project: (file: String, markdown: String)?, standard: (file: String, markdown: String)?) {
        let sources = [project, standard].compactMap { $0 }.map { (file: $0.file, note: ProjectNote(markdown: $0.markdown)) }
        self.init(sections: sources.first?.note.sections ?? [], file: sources.first?.file)
        guard let source = sources.first(where: { source in AppPosition.allCases.contains { source.note.properties[$0.rawValue] != nil } }) else { return }
        apps = [:]
        for position in AppPosition.allCases {
            guard let word = source.note.properties[position.rawValue], word.lowercased() != "none" else { continue }
            guard let app = DeckApp(rawValue: word.lowercased()) else {
                messages.append("\(source.file).md: “\(word)” is not a word for `\(position.rawValue)`. The words are board, terminal, web and none.")
                continue
            }
            if let first = self.position(of: app) {
                // An app can be in one position only: the first one counts.
                messages.append("\(source.file).md: \(app.rawValue) is in two positions. It stays at `\(first.rawValue)`, and `\(position.rawValue)` is empty.")
                continue
            }
            apps[position] = app
        }
    }

    public func position(of app: DeckApp) -> AppPosition? {
        AppPosition.allCases.first { apps[$0] == app }
    }

    /// The apps with a position in the order left, down, right; then the others in the order board, terminal, web.
    /// An app with no position can still show: key W, a task link and the search open one.
    public var ordered: [DeckApp] {
        AppPosition.allCases.compactMap { apps[$0] } + DeckApp.allCases.filter { position(of: $0) == nil }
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
    public func applicationLayout(for project: String) -> ApplicationLayout {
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
        var layout = ApplicationLayout(project: source(VaultSetup.fileName(for: project)), standard: source("Default"))
        layout.messages = unread + layout.messages
        return layout
    }
}
