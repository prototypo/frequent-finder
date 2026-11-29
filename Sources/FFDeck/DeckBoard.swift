import FFCore
import Foundation
import PMTCore
import SwiftUI

/// One column of a Kanban board, ready to show.
struct BoardColumn: Identifiable {
    let id: String
    let name: String
    /// How many tasks the column has. For Done this counts every finished task, not only the ones shown.
    let total: Int
    let isDone: Bool
    let tasks: [BoardTask]
}

/// One task of a board, ready to show.
struct BoardTask: Identifiable {
    let id: String
    let title: String
    let notes: String?
    /// The priority that counts today: "!! High", or "! Medium (due soon)" when the due day raised it.
    let priority: String?
    /// "Overdue · 12 Nov", "Today", "In 2 days"; for a finished task, "Done 26 Nov".
    let date: String?
}

/// The Kanban boards in the Deck. `PMTCore` reads, orders and changes them: the code that came from OpenPMTools.
extension DeckModel {
    /// The Done column shows this many finished tasks, the newest. Search finds the older ones.
    static let doneShown = 10

    func board(of card: ProjectCard?) -> Board? {
        card.flatMap { projectIDs[$0.name] }.flatMap { boardsFile.board(for: $0) }
    }

    /// The middle card's Kanban board, when it has one.
    var board: Board? { board(of: card) }

    /// A board's columns in the order and with the words OpenPMTools shows.
    func columns(of board: Board) -> [BoardColumn] {
        board.columns.enumerated().map { i, column in
            guard i == board.columns.count - 1 else {
                let tasks = displayOrder(column.tasks, today: today) { $0 }.map { card in
                    BoardTask(id: card.id, title: card.title, notes: card.notes,
                              priority: card.effectivePriority(today: today)
                                  .map { "\($0.symbol) \($0.label)" + (card.isRaised(today: today) ? " (due soon)" : "") },
                              date: card.due.map { dueText($0, today: today) })
                }
                return BoardColumn(id: column.id, name: column.name, total: tasks.count, isDone: false, tasks: tasks)
            }
            // The last column is Done. A task that goes there is archived, and the column shows the newest of the archive.
            let done = board.archive.sorted { $0.done > $1.done }.prefix(Self.doneShown).map {
                BoardTask(id: $0.id, title: $0.title, notes: $0.notes, priority: nil,
                          date: "Done \($0.done.formatted(.dateTime.day().month(.abbreviated)))")
            }
            return BoardColumn(id: column.id, name: column.name, total: board.archive.count, isDone: true, tasks: done)
        }
    }

    /// Shows the middle card's Kanban board in place of the cards, when it has one.
    func showBoard() {
        guard let board else { return }
        showsBoard = true
        let columns = columns(of: board)
        if !columns.contains(where: { $0.tasks.contains { $0.id == taskSelection } }) {
            taskSelection = columns.first { !$0.tasks.isEmpty }?.tasks.first?.id
        }
    }

    /// The names a new board starts with. The last column is Done.
    static let firstColumns = "To Do, Doing, Done"

    /// Opens the "new board" panel for the middle card, when it is a project of the owner's with no board.
    func startBoard() {
        guard let card, card.human != nil, board == nil else { return }
        error = nil
        boardSetup = Self.firstColumns
    }

    /// Makes the board with the columns typed in the panel, and shows it. A card that the old project list does
    /// not know gets a project of its own in the boards file, with the card's name. The core checks the names.
    func createBoard() {
        guard let card, let text = boardSetup else { return }
        let names = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let ff = Catalog.loadFrequentFinder().config
        var project = projectIDs[card.name]
        let made = change { file in
            let id = try project ?? file.addOwnProject(card.name, ff: ff)
            project = id
            try file.createBoard(project: id, columns: names)
        }
        guard made, let project else { return }
        projectIDs[card.name] = project
        boardSetup = nil
        showBoard()
    }

    func hideBoard() {
        showsBoard = false
        newTaskTitle = nil
        taskDraft = nil
        deletingTask = nil
    }

    /// Deletes the chosen task in two steps: the first call asks, the second call deletes. A deleted task cannot come back.
    /// The choice then goes to the task that was next to it.
    func deleteTask() {
        guard let board, let id = taskSelection, boardsFile.locate(id) != nil else {
            error = "Choose a task first: click it, or use the arrow keys."
            return
        }
        error = nil
        guard deletingTask == id else {
            deletingTask = id
            return
        }
        deletingTask = nil
        let before = columns(of: board)
        let column = before.first { $0.tasks.contains { $0.id == id } }
        let place = column?.tasks.firstIndex { $0.id == id } ?? 0
        guard change({ try $0.deleteCard(id) }) else { return }
        let after = self.board.map { columns(of: $0) } ?? []
        if let same = after.first(where: { $0.id == column?.id }), !same.tasks.isEmpty {
            taskSelection = same.tasks[min(place, same.tasks.count - 1)].id
        } else {
            taskSelection = after.first { !$0.tasks.isEmpty }?.tasks.first?.id
        }
    }

    /// Opens the editor for the chosen task. A finished task must come back to the board first.
    func editTask() {
        guard let id = taskSelection, let found = boardsFile.locate(id) else {
            error = "Choose a task first: click it, or use the arrow keys."
            return
        }
        guard found.column != nil else {
            error = "A finished task cannot be changed. Bring it back with shift-left first."
            return
        }
        error = nil
        taskDraft = TaskDraft(id: id, title: found.card.title, notes: found.card.notes ?? "", due: found.card.due, priority: found.card.priority)
    }

    /// Saves the editor's task and closes the editor. On a failure the editor stays open and `error` says why.
    @discardableResult
    func saveTask(_ draft: TaskDraft) -> Bool {
        let saved = change {
            try $0.editCard(draft.id, title: draft.title, notes: draft.notes)
            try $0.setDue(draft.id, draft.due)
            try $0.setPriority(draft.id, draft.priority)
        }
        if saved { taskDraft = nil }
        return saved
    }

    /// Moves the choice `dy` tasks down its column, or `dx` columns to the side. A column with no tasks is passed over.
    func chooseTask(dx: Int, dy: Int) {
        guard let board else { return }
        let columns = columns(of: board)
        guard let c = columns.firstIndex(where: { $0.tasks.contains { $0.id == taskSelection } }),
              let r = columns[c].tasks.firstIndex(where: { $0.id == taskSelection }) else {
            taskSelection = columns.first { !$0.tasks.isEmpty }?.tasks.first?.id
            return
        }
        if dy != 0 { taskSelection = columns[c].tasks[min(max(r + dy, 0), columns[c].tasks.count - 1)].id }
        var next = c + dx
        while dx != 0, columns.indices.contains(next) {
            if !columns[next].tasks.isEmpty {
                taskSelection = columns[next].tasks[min(r, columns[next].tasks.count - 1)].id
                break
            }
            next += dx
        }
    }

    /// Moves the chosen task one column left or right. A task that goes to the last column is finished.
    /// A finished task that goes left comes back to the column next to Done.
    func moveTask(_ by: Int) {
        guard let board else { return }
        guard let id = taskSelection, board.columns.contains(where: { $0.tasks.contains { $0.id == id } }) || board.archive.contains(where: { $0.id == id }) else {
            error = "Choose a task first: click it, or use the arrow keys."
            return
        }
        error = nil
        if let from = board.columns.firstIndex(where: { $0.tasks.contains { $0.id == id } }) {
            guard board.columns.indices.contains(from + by) else { return }
            change { try $0.moveCard(id, to: board.columns[from + by].name) }
        } else if by < 0, board.columns.count >= 2, board.archive.contains(where: { $0.id == id }) {
            // The core restores a task to the first column. From there it goes to the column next to Done.
            let next = board.columns[board.columns.count - 2].name
            change {
                try $0.restoreCard(id)
                if board.columns.count > 2 { try $0.moveCard(id, to: next) }
            }
        }
    }

    /// A dragged task dropped in a column, with the core's drop rule. Dropped on a task, it goes just before it
    /// (after it when `below`) and takes its priority. Dropped on empty space, it goes last and keeps its priority.
    /// The last column finishes it. A finished task cannot be dragged.
    @discardableResult
    func dropTask(_ id: String, to column: String, onto target: String?, below: Bool) -> Bool {
        guard let board, board.columns.contains(where: { $0.tasks.contains { $0.id == id } }) else { return false }
        var result: DropResult?
        guard change({ result = try $0.dropCard(id, to: column, onto: target, below: below, today: today) }) else { return false }
        taskSelection = id
        if result?.priorityChanged == true {
            // The drop can change the priority without a word on screen at the moment it happens; VoiceOver says it.
            let label = boardsFile.locate(id)?.card.effectivePriority(today: today)?.label ?? "None"
            AccessibilityNotification.Announcement("Priority changed to \(label)").post()
        }
        return true
    }

    /// Finishes the chosen task: moves it to the last column.
    func finishTask() {
        guard let board, let id = taskSelection, let done = board.columns.last,
              board.columns.contains(where: { $0.tasks.contains { $0.id == id } }) else { return }
        change { try $0.moveCard(id, to: done.name) }
    }

    /// Adds the task typed in the "new task" field to the first column, and chooses it.
    func addTask() {
        guard let project = card.flatMap({ projectIDs[$0.name] }), let title = newTaskTitle else { return }
        newTaskTitle = nil
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        var id: String?
        if change({ id = try $0.addCard(project: project, title: title) }) { taskSelection = id }
    }

    /// Applies a change to the newest contents of the boards file, and saves it with its sync stamps.
    /// A boards file that cannot be read is never written.
    @discardableResult
    func change(_ edit: (inout BoardsFile) throws -> Void) -> Bool {
        do {
            // A project list that cannot be read counts as empty. The store only uses it to drop
            // own projects that are now in that list, so an empty one drops nothing.
            boardsFile = try BoardsStore().update(ff: Catalog.loadFrequentFinder().config, edit)
            error = nil
            return true
        } catch {
            self.error = "\(error)"
            return false
        }
    }
}
