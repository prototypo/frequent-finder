import Foundation

/// The link from a card to its Kanban board in OpenPMTools. OpenPMTools opens `openpmtools://project/<id>`
/// and matches a board to a project by the id the project has in the old project list (`Config`).
public enum Kanban {
    /// OpenPMTools' data file: `$PMT_CONFIG` if set, else `~/.config/openpmtools/boards.json`.
    public static var defaultURL: URL {
        if let path = ProcessInfo.processInfo.environment["PMT_CONFIG"] {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/openpmtools/boards.json")
    }

    /// One task of a board, as OpenPMTools keeps it. `priority` is low, medium or high; `due` is a day, `2026-11-30`.
    public struct Task: Equatable, Sendable, Decodable {
        public var title: String
        public var notes: String?
        public var priority: String?
        public var due: String?

        public init(title: String, notes: String? = nil, priority: String? = nil, due: String? = nil) {
            self.title = title
            self.notes = notes
            self.priority = priority
            self.due = due
        }
    }

    /// One column of a board, with its tasks in order.
    public struct Column: Equatable, Sendable {
        public var name: String
        public var tasks: [Task]

        public init(name: String, tasks: [Task]) {
            self.name = name
            self.tasks = tasks
        }
    }

    /// A card's board: the link that opens it in OpenPMTools, and its columns.
    public struct Board: Equatable, Sendable {
        public var link: String
        public var columns: [Column]
    }

    /// The columns of each project's board, by project id. Empty when the file is missing or cannot be read.
    public static func columns(at url: URL = defaultURL) -> [UUID: [Column]] {
        struct File: Decodable {
            struct Board: Decodable {
                struct Column: Decodable {
                    let name: String
                    let tasks: [Task]?
                }
                let project: UUID
                let columns: [Column]?
            }
            let boards: [Board]
        }
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
        return Dictionary(file.boards.map { board in
            (board.project, (board.columns ?? []).map { Column(name: $0.name, tasks: $0.tasks ?? []) })
        }, uniquingKeysWith: { first, _ in first })
    }

    /// The board of each card that has one, by card name.
    public static func boards(for cards: [ProjectCard], config: Config, columns: [UUID: [Column]]) -> [String: Board] {
        var boards: [String: Board] = [:]
        for card in cards {
            if let id = card.projectID(in: config), let columns = columns[id] {
                boards[card.name] = Board(link: "openpmtools://project/\(id.uuidString.lowercased())", columns: columns)
            }
        }
        return boards
    }
}

extension ProjectCard {
    /// The project's id in the old project list: the note's `id` property, else the id of the project
    /// there that has this card's name. A renamed note needs the `id` property.
    public func projectID(in config: Config) -> UUID? {
        property("id").flatMap { UUID(uuidString: $0) }
            ?? config.projects.first { VaultSetup.fileName(for: $0.name).caseInsensitiveCompare(name) == .orderedSame }?.id
    }
}
