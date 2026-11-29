import Testing
import Foundation
import FFCore
@testable import PMTCore

@Test func missingFileIsEmpty() throws {
    #expect(try tempStore().load() == BoardsFile())
}

@Test func roundTrip() throws {
    let store = try tempStore()
    let p = OwnProject(id: UUID(), name: "Own")
    let card = Card(id: "a1", title: "T", notes: "n", created: Date(timeIntervalSince1970: 1_700_000_000))
    let arch = ArchivedCard(card, fromColumn: "Done", done: Date(timeIntervalSince1970: 1_700_000_100))
    let file = BoardsFile(ownProjects: [p], boards: [
        Board(project: p.id, columns: [Column(name: "Todo", tasks: [card]), Column(name: "Done")], archive: [arch])])
    try store.save(file)
    #expect(try store.load() == file)
    #expect(arch.card == card)
}

@Test func brokenFileThrowsBadConfig() throws {
    let store = try tempStore()
    try "not json".write(to: store.url, atomically: true, encoding: .utf8)
    #expect(throws: PMTError.self) { try store.load() }
    #expect(try String(contentsOf: store.url, encoding: .utf8) == "not json")
}

@Test func updateKeepsOutsideChanges() throws {
    let store = try tempStore()
    let a = OwnProject(id: UUID(), name: "A"), b = OwnProject(id: UUID(), name: "B")
    try store.save(BoardsFile(ownProjects: [a], boards: []))
    var other = try store.load(); other.ownProjects.append(b); try store.save(other)
    let result = try store.update(ff: FFCore.Config()) { $0.boards.append(Board(project: a.id, columns: [], archive: [])) }
    #expect(result.ownProjects == [a, b] && result.boards.count == 1)
}

@Test func defaultURLHonoursPMTConfig() {
    setenv("PMT_CONFIG", "~/x/boards.json", 1)
    defer { unsetenv("PMT_CONFIG") }
    #expect(BoardsStore.defaultURL.path == NSHomeDirectory() + "/x/boards.json")
}

@Test func boardsMoveToTheVaultOneTime() throws {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pmt-move-\(UUID().uuidString)")
    let old = dir.appendingPathComponent("config/openpmtools/boards.json"), new = dir.appendingPathComponent("FF Claude/Kanban/boards.json")
    let fm = FileManager.default
    var file = BoardsFile()
    let project = UUID()
    try file.createBoard(project: project, columns: ["To Do", "Done"])
    try file.addCard(project: project, title: "A task")
    try BoardsStore(url: old).save(file)
    // As read back from the file: a saved time has whole seconds.
    file = try BoardsStore(url: old).load()

    // No vault folder yet: nothing moves.
    #expect(try !BoardsStore.migrate(from: old, to: new, environment: [:]))
    try fm.createDirectory(at: dir.appendingPathComponent("FF Claude"), withIntermediateDirectories: true)
    // `$PMT_CONFIG` names the file: nothing moves.
    #expect(try !BoardsStore.migrate(from: old, to: new, environment: ["PMT_CONFIG": "/x"]))
    #expect(fm.fileExists(atPath: old.path) && !fm.fileExists(atPath: new.path))

    // The move: the vault has the same boards, and the old file stays as a copy with its new name.
    #expect(try BoardsStore.migrate(from: old, to: new, environment: [:]))
    #expect(try BoardsStore(url: new).load() == file)
    #expect(!fm.fileExists(atPath: old.path))
    let copy = old.deletingLastPathComponent().appendingPathComponent(BoardsStore.movedName)
    #expect(try BoardsStore(url: copy).load() == file)

    // A second time, or an old file that comes back: the vault's boards stay.
    try BoardsStore(url: old).save(BoardsFile())
    #expect(try !BoardsStore.migrate(from: old, to: new, environment: [:]))
    #expect(try BoardsStore(url: new).load() == file)

    // A file that cannot be read is not moved.
    let bad = dir.appendingPathComponent("bad/boards.json"), other = dir.appendingPathComponent("FF Claude/Other/boards.json")
    try fm.createDirectory(at: bad.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: bad)
    #expect(throws: (any Error).self) { try BoardsStore.migrate(from: bad, to: other, environment: [:]) }
    #expect(fm.fileExists(atPath: bad.path) && !fm.fileExists(atPath: other.path))
}

@Test func aSaveOfAnotherFileWritesNoCopy() throws {
    // Only the vault's boards get the copy for the backup job. A store on any other file leaves the copy alone.
    let store = try tempStore()
    let before = try? Data(contentsOf: BoardsStore.copyURL)
    try store.save(BoardsFile(ownProjects: [OwnProject(name: "A")], boards: []))
    #expect((try? Data(contentsOf: BoardsStore.copyURL)) == before)
    let copy = store.url.deletingLastPathComponent().appendingPathComponent("copy/boards.json")
    BoardsStore.writeCopy(Data("x".utf8), to: copy)
    #expect(try Data(contentsOf: copy) == Data("x".utf8))
}
