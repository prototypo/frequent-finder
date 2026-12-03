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

/// What the board's column panel shows: its menu, or the field for a column's new name or a new column's name.
enum ColumnPanel: Equatable {
    case menu
    case rename(String)
    case add(String)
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
    /// The name of the task's project. Only the Big Board shows it.
    var tag: String?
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

    /// An open task with the words OpenPMTools shows for its priority and its due day.
    private func boardTask(_ card: Card, tag: String? = nil) -> BoardTask {
        BoardTask(id: card.id, title: card.title, notes: card.notes,
                  priority: card.effectivePriority(today: today)
                      .map { "\($0.symbol) \($0.label)" + (card.isRaised(today: today) ? " (due soon)" : "") },
                  date: card.due.map { dueText($0, today: today) }, tag: tag)
    }

    private func boardTask(_ done: ArchivedCard, tag: String? = nil) -> BoardTask {
        BoardTask(id: done.id, title: done.title, notes: done.notes, priority: nil,
                  date: "Done \(done.done.formatted(.dateTime.day().month(.abbreviated)))", tag: tag)
    }

    /// A board's columns in the order and with the words OpenPMTools shows.
    func columns(of board: Board) -> [BoardColumn] {
        board.columns.enumerated().map { i, column in
            guard i == board.columns.count - 1 else {
                let tasks = displayOrder(column.tasks, today: today) { $0 }.map { boardTask($0) }
                return BoardColumn(id: column.id, name: column.name, total: tasks.count, isDone: false, tasks: tasks)
            }
            // The last column is Done. A task that goes there is archived, and the column shows the newest of the archive.
            let done = board.archive.sorted { $0.done > $1.done }.prefix(Self.doneShown).map { boardTask($0) }
            return BoardColumn(id: column.id, name: column.name, total: board.archive.count, isDone: true, tasks: done)
        }
    }

    /// The Big Board: every board's columns joined by name, with the core's rule, and each task with its project's name.
    /// A Done column shows the newest finished tasks of all the boards that end with that column.
    var bigColumns: [BoardColumn] {
        let tag = projectName
        return boardsFile.bigBoard(today: today).map { column in
            var tasks = column.cards.map { boardTask($0.card, tag: tag($0.project)) }
            var total = tasks.count
            if column.isDone {
                let done = boardsFile.boards.filter { $0.columns.last?.name.caseInsensitiveCompare(column.name) == .orderedSame }
                    .flatMap { board in board.archive.map { (project: board.project, task: $0) } }
                    .sorted { $0.task.done > $1.task.done }
                total += done.count
                tasks += done.prefix(Self.doneShown).map { boardTask($0.task, tag: tag($0.project)) }
            }
            return BoardColumn(id: "big " + column.name.lowercased(), name: column.name, total: total, isDone: column.isDone, tasks: tasks)
        }
    }

    /// The name of a board's project: its card's name, else its name in the boards file.
    var projectName: (UUID) -> String {
        let cards = Dictionary(projectIDs.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
        let own = boardsFile.ownProjects
        return { project in cards[project] ?? own.first { $0.id == project }?.name ?? "No card" }
    }

    /// The projects that have a board, by name: the ones a new task on the Big Board can go to.
    var boardProjects: [(id: UUID, name: String)] {
        let name = projectName
        return boardsFile.boards.map { (id: $0.project, name: name($0.project)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The columns of the board that shows: the Big Board, or the middle card's board.
    var shownColumns: [BoardColumn] { bigBoard ? bigColumns : board.map { columns(of: $0) } ?? [] }

    /// The board a task is on. On the Big Board each task acts on its own board.
    private func ownBoard(of task: String) -> Board? {
        boardsFile.locate(task).flatMap { boardsFile.board(for: $0.project) }
    }

    /// Shows the middle card's Kanban board in place of the cards, when it has one.
    func showBoard() {
        // Only a project card has a place below it. A board of another card has no place to show: without this,
        // the task search or a task link went to a screen with nothing on it.
        guard let card, card.isProject else {
            if let card, board != nil { error = "\(card.name) is not a project card. The Deck shows a board only for a project card." }
            return
        }
        guard board != nil else {
            // A project with no board: its application card, with the "new board" panel. When the panel closes
            // with no board made, the owner is on the application card.
            below = .card
            return startBoard()
        }
        bigBoard = false
        below = .app(.board)
        chooseFirstTask()
    }

    /// Shows the Big Board in place of the cards, or in place of a project's board.
    func showBigBoard() {
        // From a project's board: the Big Board goes back to that board, with the same task chosen.
        let from = showsBoard && !bigBoard ? taskSelection ?? "" : nil
        hideBoard()
        boardUnderBig = from
        error = nil
        // The Big Board belongs to no project and has no position: what is below the middle card stays as it is.
        bigBoard = true
        chooseFirstTask()
    }

    /// Shift-up, Esc, or B on the Big Board: goes one step back. The Big Board goes back to the project's board
    /// when it came from one. Every other board goes back to its card.
    func closeBoard() {
        guard bigBoard else {
            // A project's board: back to the project's application card.
            hideBoard()
            below = .card
            return
        }
        guard let task = boardUnderBig, board != nil else { return hideBoard() }
        hideBoard()
        taskSelection = task.isEmpty ? nil : task
        showBoard()
    }

    private func chooseFirstTask() {
        let columns = shownColumns
        columnChoice = nil
        if !columns.contains(where: { $0.tasks.contains { $0.id == taskSelection } }) {
            taskSelection = columns.first { !$0.tasks.isEmpty }?.tasks.first?.id
        }
    }

    /// Opens the "new task" field. On the Big Board it is a panel that also asks for the project:
    /// it starts with the project of the chosen task, and the up and down arrows change it.
    func startTask() {
        error = nil
        if bigBoard {
            let projects = boardProjects
            guard !projects.isEmpty else {
                error = "No project has a board yet."
                return
            }
            let chosen = taskSelection.flatMap { boardsFile.locate($0)?.project }
            newTaskProject = projects.contains { $0.id == chosen } ? chosen : projects.contains { $0.id == newTaskProject } ? newTaskProject : projects[0].id
        }
        newTaskTitle = ""
    }

    /// The next or the last project in the Big Board's "new task" panel, round the list.
    func changeTaskProject(_ by: Int) {
        let projects = boardProjects
        guard !projects.isEmpty else { return }
        let i = projects.firstIndex { $0.id == newTaskProject } ?? 0
        newTaskProject = projects[((i + by) % projects.count + projects.count) % projects.count].id
    }

    /// The names a new board starts with. The last column is Done.
    static let firstColumns = "To Do, Doing, Done"

    /// Opens the "new board" panel for the middle card, when it is a project of the owner's with no board.
    func startBoard() {
        guard let card, card.isProject, board == nil else { return }
        error = nil
        boardSetup = Self.firstColumns
    }

    /// Makes the board with the columns typed in the panel, and shows it. A card that the old project list does
    /// not know gets a project of its own in the boards file, with the card's name. The core checks the names.
    func createBoard() {
        guard let card, let text = boardSetup else { return }
        let names = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let ff = projectList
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

    /// Closes the Big Board and every panel of a board. It does not change what shows below the middle card.
    func hideBoard() {
        bigBoard = false
        boardUnderBig = nil
        newTaskTitle = nil
        taskDraft = nil
        deletingTask = nil
        columnPanel = nil
        deletingBoard = false
        undeleteChoice = nil
    }

    /// Deletes the middle card's whole board, with its open and finished tasks, in two steps: the first call asks,
    /// the second deletes. The board goes to the trash and can come back. The card then has no board.
    func deleteBoard() {
        guard let board, !bigBoard else { return }
        error = nil
        guard deletingBoard else {
            deletingBoard = true
            return
        }
        deletingBoard = false
        if apply({ store, ff in try store.trashBoard(project: board.project, force: true, ff: ff) }) {
            hideBoard()
            below = .card
        }
    }

    /// Deletes the chosen task in two steps: the first call asks, the second call deletes. The task goes to the trash.
    /// The choice then goes to the task that was next to it.
    func deleteTask() {
        guard let id = taskSelection, boardsFile.locate(id) != nil else {
            error = "Choose a task first: click it, or use the arrow keys."
            return
        }
        error = nil
        guard deletingTask == id else {
            deletingTask = id
            return
        }
        deletingTask = nil
        let before = shownColumns
        let column = before.first { $0.tasks.contains { $0.id == id } }
        let place = column?.tasks.firstIndex { $0.id == id } ?? 0
        guard apply({ store, ff in try store.trashCard(id, ff: ff) }) else { return }
        let after = shownColumns
        if let same = after.first(where: { $0.id == column?.id }) {
            // The column stays the chosen one, also when its last task is gone.
            columnChoice = same.id
            taskSelection = same.tasks.isEmpty ? nil : same.tasks[min(place, same.tasks.count - 1)].id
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
        let columns = shownColumns
        guard let column = chosenColumn(in: columns), let c = columns.firstIndex(where: { $0.id == column.id }) else { return }
        let r = column.tasks.firstIndex { $0.id == taskSelection }
        if dy != 0, !column.tasks.isEmpty {
            taskSelection = column.tasks[min(max((r ?? -1) + dy, 0), column.tasks.count - 1)].id
        }
        if dx != 0, columns.indices.contains(c + dx) {
            // A column with no tasks can be chosen too: its name can change, and it can get a task.
            let next = columns[c + dx]
            columnChoice = next.id
            taskSelection = next.tasks.isEmpty ? nil : next.tasks[min(r ?? 0, next.tasks.count - 1)].id
        }
    }

    /// The chosen column: the column of the chosen task, else the column the arrows went to, else the first.
    func chosenColumn(in columns: [BoardColumn]) -> BoardColumn? {
        columns.first { $0.tasks.contains { $0.id == taskSelection } } ?? columns.first { $0.id == columnChoice } ?? columns.first
    }

    /// The column a new task goes to: the chosen column, or the first when Done is chosen.
    func newTaskColumn(in columns: [BoardColumn]) -> BoardColumn? {
        chosenColumn(in: columns).flatMap { $0.isDone ? nil : $0 } ?? columns.first
    }

    // MARK: Columns

    func openColumnPanel() {
        guard !bigBoard else {
            error = "To change a column, go to the board of a project."
            return
        }
        guard board != nil else { return }
        error = nil
        columnPanel = .menu
    }

    /// The chosen column of the middle card's board, with its place and the board's project.
    private var columnInPlace: (project: UUID, index: Int, column: PMTCore.Column)? {
        guard let board, let chosen = chosenColumn(in: columns(of: board)),
              let index = board.columns.firstIndex(where: { $0.id == chosen.id }) else { return nil }
        return (board.project, index, board.columns[index])
    }

    /// Gives the chosen column a new name. The core checks the name.
    func renameColumn(to name: String) {
        guard let place = columnInPlace else { return }
        if change({ try $0.renameColumn(place.column.name, to: name, project: place.project) }) { columnPanel = nil }
    }

    /// Adds a column after the chosen one, and chooses it. A new column is never after Done.
    func addColumn(_ name: String) {
        guard let place = columnInPlace else { return }
        guard change({ try $0.addColumn(name, project: place.project, at: place.index + 1) }) else { return }
        columnPanel = nil
        taskSelection = nil
        columnChoice = board?.columns.first { $0.name.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame }?.id
    }

    /// Moves the chosen column one place left or right. Done stays last.
    func moveColumn(_ by: Int) {
        guard let place = columnInPlace, place.index + by >= 0 else { return }
        change { try $0.moveColumn(place.column.name, to: place.index + by, project: place.project) }
    }

    /// Deletes the chosen column. The core lets only a column with no tasks go, and not Done.
    func removeColumn() {
        guard let place = columnInPlace, let board else { return }
        guard change({ try $0.removeColumn(place.column.name, project: place.project) }) else { return }
        columnPanel = nil
        taskSelection = nil
        columnChoice = board.columns.indices.contains(place.index + 1) ? board.columns[place.index + 1].id : nil
    }


    /// Moves the chosen task one column left or right. A task that goes to the last column is finished.
    /// A finished task that goes left comes back to the column next to Done.
    /// On the Big Board the task moves on its own board: its next column can be more than one column away there.
    func moveTask(_ by: Int) {
        guard let id = taskSelection, let board = ownBoard(of: id) else {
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
        guard let board = ownBoard(of: id), board.columns.contains(where: { $0.tasks.contains { $0.id == id } }) else { return false }
        // On the Big Board a task can only go to a column that its own board has.
        guard let own = board.columns.first(where: { $0.name.caseInsensitiveCompare(column) == .orderedSame }) else {
            error = "The board of this task has no column “\(column)”."
            return false
        }
        var result: DropResult?
        guard change({ result = try $0.dropCard(id, to: own.name, onto: target, below: below, today: today) }) else { return false }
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
        guard let id = taskSelection, let board = ownBoard(of: id), let done = board.columns.last,
              board.columns.contains(where: { $0.tasks.contains { $0.id == id } }) else { return }
        change { try $0.moveCard(id, to: done.name) }
    }

    /// Adds the task typed in the "new task" field to the chosen column, and chooses it. Never to Done: then the first column.
    /// On the Big Board it goes to the panel's project: to the column with the chosen column's name when that
    /// project's board has one, else to its first column.
    func addTask() {
        guard let title = newTaskTitle else { return }
        newTaskTitle = nil
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let project: UUID, column: String?
        if bigBoard {
            guard let chosen = newTaskProject, let own = boardsFile.board(for: chosen) else { return }
            let wanted = newTaskColumn(in: bigColumns)?.name
            project = chosen
            column = own.columns.dropLast().first { $0.name.caseInsensitiveCompare(wanted ?? "") == .orderedSame }?.name
        } else {
            guard let board else { return }
            project = board.project
            column = newTaskColumn(in: columns(of: board))?.name
        }
        var id: String?
        if change({ id = try $0.addCard(project: project, title: title, column: column) }) { taskSelection = id }
    }

    /// Applies a change to the newest contents of the boards file, and saves it with its sync stamps.
    /// A boards file that cannot be read is never written.
    @discardableResult
    func change(_ edit: (inout BoardsFile) throws -> Void) -> Bool {
        apply { store, ff in try store.update(ff: ff, edit) }
    }

    /// Runs one of the store's changes, takes its result as the boards, and reads the trash again.
    @discardableResult
    private func apply(_ work: (BoardsStore, FFCore.Config) throws -> BoardsFile) -> Bool {
        do {
            // The store uses the project list only to drop own projects that are now in that list.
            boardsFile = try work(BoardsStore(), projectList)
            error = nil
            loadTrash()
            return true
        } catch {
            self.error = "\(error)"
            return false
        }
    }

    // MARK: Undelete

    /// A trash that cannot be read is shown as empty; a delete then says why it cannot run.
    func loadTrash() {
        let read = (try? BoardsStore().trash.load()) ?? Trash()
        if read != trash { trash = read }
    }

    /// The deleted tasks that can come back to the board that shows: all of them on the Big Board.
    var deletedTasks: [Trash.Task] {
        bigBoard ? trash.tasks.filter { boardsFile.board(for: $0.project) != nil } : trash.tasks.filter { $0.project == board?.project }
    }

    /// The deleted board of a card that has no board now.
    func deletedBoard(of card: ProjectCard?) -> Trash.DeletedBoard? {
        guard let project = card.flatMap({ projectIDs[$0.name] }), boardsFile.board(for: project) == nil else { return nil }
        return trash.boards.first { $0.board.project == project }
    }

    /// Opens the board's "deleted tasks" panel.
    func openUndelete() {
        guard !deletedTasks.isEmpty else {
            error = "No task was deleted here in the last \(Trash.days) days."
            return
        }
        error = nil
        undeleteChoice = 0
    }

    func chooseDeleted(_ by: Int) {
        guard let choice = undeleteChoice else { return }
        undeleteChoice = min(max(choice + by, 0), max(deletedTasks.count - 1, 0))
    }

    /// Brings the chosen deleted task back to its board, and chooses it there.
    func undeleteTask() {
        let tasks = deletedTasks
        guard let choice = undeleteChoice, tasks.indices.contains(choice) else { return }
        let id = tasks[choice].card.id
        guard apply({ store, ff in try store.undeleteCard(id, ff: ff) }) else { return }
        taskSelection = id
        undeleteChoice = deletedTasks.isEmpty ? nil : min(choice, deletedTasks.count - 1)
    }

    /// Brings the middle card's deleted board back, with all its tasks, and shows it.
    func undeleteBoard() {
        guard let deleted = deletedBoard(of: card) else { return }
        if apply({ store, ff in try store.undeleteBoard(project: deleted.board.project, ff: ff) }) { showBoard() }
    }
}
