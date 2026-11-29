import Foundation
import FFCore

/// The tasks and boards that were deleted, kept for a time so that they can come back.
/// It is a file of its own, `trash.json` next to the boards file.
// ponytail: the trash is not merged between devices as the boards are; each device that deletes has its own.
// Merge it like the boards when two devices share one boards file and both delete.
public struct Trash: Codable, Equatable, Sendable {
    public struct Task: Codable, Equatable, Sendable {
        public var project: UUID
        /// The column the task was in. Nil for a finished task.
        public var column: String?
        public var card: Card
        /// For a finished task: when it was finished, and the column it came from.
        public var done: Date?
        public var fromColumn: String?
        public var deleted: Date
    }

    public struct DeletedBoard: Codable, Equatable, Sendable {
        public var board: Board
        public var deleted: Date
    }

    /// Newest first.
    public var tasks: [Task] = []
    public var boards: [DeletedBoard] = []

    public init() {}

    /// A deleted thing stays this many days.
    public static let days = 30

    /// Takes out what was deleted more than `days` ago.
    public mutating func prune(now: Date) {
        let cutoff = now.addingTimeInterval(-Double(Self.days) * 86400)
        tasks.removeAll { $0.deleted < cutoff }
        boards.removeAll { $0.deleted < cutoff }
    }
}

extension BoardsFile {
    /// Deletes a task, open or finished, and keeps it in `trash`.
    public mutating func deleteCard(_ id: String, into trash: inout Trash, now: Date = Date()) throws {
        guard let found = locate(id) else { throw PMTError.noSuchTask(id) }
        let from = board(for: found.project)?.archive.first { $0.id == found.card.id }?.fromColumn
        try deleteCard(id)
        trash.tasks.insert(Trash.Task(project: found.project, column: found.column, card: found.card, done: found.done,
                                      fromColumn: from, deleted: now), at: 0)
    }

    /// Deletes a board with all its tasks, and keeps it in `trash`.
    public mutating func deleteBoard(project: UUID, force: Bool, into trash: inout Trash, now: Date = Date()) throws {
        let board = board(for: project)
        try deleteBoard(project: project, force: force)
        if let board { trash.boards.insert(Trash.DeletedBoard(board: board, deleted: now), at: 0) }
    }

    /// Brings a deleted task back to its board: to its column when the board still has one with that name,
    /// else to the first column. A finished task comes back as finished. The board must be there.
    public mutating func undeleteCard(_ id: String, from trash: inout Trash) throws {
        guard let i = trash.tasks.firstIndex(where: { $0.card.id == id }) else { throw PMTError.noSuchTask(id) }
        let task = trash.tasks[i]
        guard let b = boards.firstIndex(where: { $0.project == task.project }), !boards[b].columns.isEmpty else { throw PMTError.noBoard }
        // A task with this id is on a board already: it is back. Only the trash has work to do.
        if locate(id) == nil {
            if let done = task.done {
                boards[b].archive.append(ArchivedCard(task.card, fromColumn: task.fromColumn ?? boards[b].columns[0].name, done: done))
            } else {
                let working = boards[b].columns.dropLast()
                let c = working.firstIndex { $0.name.caseInsensitiveCompare(task.column ?? "") == .orderedSame } ?? 0
                boards[b].columns[c].tasks.append(task.card)
            }
        }
        trash.tasks.remove(at: i)
    }

    /// Brings a deleted board back, with its columns and tasks. The project must have no board now.
    public mutating func undeleteBoard(project: UUID, from trash: inout Trash) throws {
        guard let i = trash.boards.firstIndex(where: { $0.board.project == project }) else { throw PMTError.noBoard }
        if board(for: project) != nil { throw PMTError.boardExists }
        var board = trash.boards[i].board
        // One id is one task. A task whose id is on another board now stays out.
        for c in board.columns.indices { board.columns[c].tasks.removeAll { locate($0.id) != nil } }
        board.archive.removeAll { locate($0.id) != nil }
        boards.append(board)
        trash.boards.remove(at: i)
    }
}

/// Reads and writes the trash file.
public struct TrashStore: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    /// A missing file is an empty trash. A file that cannot be read throws `PMTError.badConfig`.
    public func load() throws -> Trash {
        guard FileManager.default.fileExists(atPath: url.path) else { return Trash() }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Trash.self, from: try Data(contentsOf: url))
        } catch {
            throw PMTError.badConfig("\(url.path): \(error.localizedDescription)")
        }
    }

    public func save(_ trash: Trash) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(trash).write(to: url, options: .atomic)
    }
}

extension BoardsStore {
    /// The trash of this boards file: `trash.json` next to it.
    public var trash: TrashStore { TrashStore(url: url.deletingLastPathComponent().appendingPathComponent("trash.json")) }

    /// Deletes a task to the trash. The trash is saved before the boards, so the task is never in neither file.
    @discardableResult
    public func trashCard(_ id: String, ff: FFCore.Config, now: Date = Date()) throws -> BoardsFile {
        var bin = try trash.load()
        return try update(ff: ff) { file in
            try file.deleteCard(id, into: &bin, now: now)
            bin.prune(now: now)
            try trash.save(bin)
        }
    }

    /// Deletes a board to the trash. The trash is saved before the boards.
    @discardableResult
    public func trashBoard(project: UUID, force: Bool, ff: FFCore.Config, now: Date = Date()) throws -> BoardsFile {
        var bin = try trash.load()
        return try update(ff: ff) { file in
            try file.deleteBoard(project: project, force: force, into: &bin, now: now)
            bin.prune(now: now)
            try trash.save(bin)
        }
    }

    /// Brings a deleted task back. The boards are saved before the trash, so the task is never in neither file.
    @discardableResult
    public func undeleteCard(_ id: String, ff: FFCore.Config) throws -> BoardsFile {
        var bin = try trash.load()
        let file = try update(ff: ff) { try $0.undeleteCard(id, from: &bin) }
        try trash.save(bin)
        return file
    }

    /// Brings a deleted board back. The boards are saved before the trash.
    @discardableResult
    public func undeleteBoard(project: UUID, ff: FFCore.Config) throws -> BoardsFile {
        var bin = try trash.load()
        let file = try update(ff: ff) { try $0.undeleteBoard(project: project, from: &bin) }
        try trash.save(bin)
        return file
    }
}
