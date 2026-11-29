import FFCore
import Foundation
import Testing
@testable import PMTCore

@Test func deletedTasksAndBoardsComeBackFromTheTrash() throws {
    let store = try tempStore()
    let ff = FFCore.Config()
    let project = UUID()
    var open = "", done = ""
    try store.update(ff: ff) {
        try $0.createBoard(project: project, columns: ["To Do", "Doing", "Done"])
        open = try $0.addCard(project: project, title: "Open", notes: "N", column: "Doing")
        done = try $0.addCard(project: project, title: "Finished")
        try $0.moveCard(done, to: "Done")
    }
    let before = try store.load()

    // A delete goes to the trash: the boards lose the task and get its tombstone, the trash keeps it.
    try store.trashCard(open, ff: ff)
    try store.trashCard(done, ff: ff)
    #expect(try store.load().locate(open) == nil && store.load().locate(done) == nil)
    #expect(try store.trash.load().tasks.map(\.card.id) == [done, open])
    #expect(throws: PMTError.noSuchTask(open)) { try store.trashCard(open, ff: ff) }

    // Each comes back where it was, with its id: the open one in its column, the finished one as finished.
    try store.undeleteCard(open, ff: ff)
    try store.undeleteCard(done, ff: ff)
    let back = try store.load()
    #expect(back.locate(open)?.column == "Doing" && back.locate(open)?.card.notes == "N")
    #expect(back.locate(done)?.column == nil && back.board(for: project)?.archive.first?.fromColumn == "To Do")
    #expect(back.boards == before.boards)
    #expect(try store.trash.load() == Trash())
    // A task that came back has no tombstone, so a sync does not delete it again.
    #expect(back.deleted.isEmpty)
    #expect(throws: PMTError.noSuchTask(open)) { try store.undeleteCard(open, ff: ff) }

    // A column that is gone: the task comes back to the first column.
    try store.trashCard(open, ff: ff)
    try store.update(ff: ff) { try $0.renameColumn("Doing", to: "Now", project: project) }
    try store.undeleteCard(open, ff: ff)
    #expect(try store.load().locate(open)?.column == "To Do")

    // A whole board goes to the trash with its tasks, and comes back with them.
    // A task that was deleted before its board needs the board back first.
    try store.trashCard(done, ff: ff)
    let whole = try store.load().board(for: project)
    try store.trashBoard(project: project, force: true, ff: ff)
    #expect(try store.load().board(for: project) == nil)
    #expect(throws: PMTError.noBoard) { try store.undeleteCard(done, ff: ff) }
    try store.undeleteBoard(project: project, ff: ff)
    #expect(try store.load().board(for: project) == whole)
    #expect(try store.trash.load().boards.isEmpty)
    try store.undeleteCard(done, ff: ff)
    #expect(try store.load().locate(done)?.column == nil)
    #expect(throws: PMTError.boardExists) {
        var file = try store.load(), bin = Trash()
        bin.boards = [Trash.DeletedBoard(board: whole!, deleted: Date())]
        try file.undeleteBoard(project: project, from: &bin)
    }
}

@Test func theTrashForgetsAfterThirtyDays() throws {
    var file = BoardsFile(), bin = Trash()
    let project = UUID(), now = Date()
    try file.createBoard(project: project, columns: ["To Do", "Done"])
    let old = try file.addCard(project: project, title: "Old"), new = try file.addCard(project: project, title: "New")
    try file.deleteCard(old, into: &bin, now: now.addingTimeInterval(-31 * 86400))
    try file.deleteCard(new, into: &bin, now: now.addingTimeInterval(-29 * 86400))
    bin.prune(now: now)
    #expect(bin.tasks.map(\.card.id) == [new])
}
