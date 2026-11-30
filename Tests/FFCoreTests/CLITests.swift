import Foundation
import Testing
@testable import FFCore

private struct Env {
    let dir: String
    let store: ConfigStore

    init() throws {
        dir = try makeTempDir()
        store = ConfigStore(url: URL(fileURLWithPath: dir + "/cfg/projects.json"))
    }

    @discardableResult
    func ff(_ args: String...) throws -> String {
        try CLI.run(args, store: store, cwd: dir)
    }
}

@Test func addListAndJSON() throws {
    let env = try Env()
    try FileManager.default.createDirectory(atPath: env.dir + "/my proj", withIntermediateDirectories: true)
    #expect(try env.ff("list") == "No projects. Add one with: ff add <path>")
    try env.ff("add", "my proj")
    try env.ff("add", ".", "--name", "Root")
    #expect(try env.ff("list") == "my proj\t\(env.dir)/my proj\nRoot\t\(env.dir)")
    #expect(try env.ff("list", "--json").contains(#""name" : "Root""#))
}

@Test func addWithID() throws {
    let env = try Env()
    try env.ff("add", "--name", "Book", "--id", "6F9619FF-8B86-D011-B42D-00CF4FC964FF")
    #expect(try env.ff("list", "--json").contains(#""id" : "6F9619FF-8B86-D011-B42D-00CF4FC964FF""#))
    #expect(throws: FFError.usage(CLI.usage)) { try env.ff("add", "--name", "X", "--id", "nope") }
}

@Test func usageErrors() throws {
    let env = try Env()
    for args in [[], ["bogus"], ["add"], ["add", "x", "--name"], ["terminal", "kitty"], ["file", "add", "p"], ["url", "zap", "p", "u"]] {
        #expect(throws: FFError.usage(CLI.usage)) { try CLI.run(args, store: env.store, cwd: env.dir) }
    }
    #expect(try env.ff("help") == CLI.usage)
}

@Test func terminalGetAndSet() throws {
    let env = try Env()
    #expect(try env.ff("terminal") == "terminal")
    try env.ff("terminal", "iTerm")
    #expect(try env.ff("terminal") == "iterm")
}

@Test func brokenConfigIsNotOverwritten() throws {
    let env = try Env()
    try FileManager.default.createDirectory(at: env.store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{ not json".utf8).write(to: env.store.url)
    #expect { try env.ff("add", ".") } throws: { error in
        if case FFError.badConfig = error { return true }
        return false
    }
    #expect(try String(contentsOf: env.store.url, encoding: .utf8) == "{ not json")
}

@Test func readOnlyCommandsDoNotCreateFile() throws {
    let env = try Env()
    try env.ff("list")
    try env.ff("terminal")
    #expect(!FileManager.default.fileExists(atPath: env.store.url.path))
}

@Test func renameRemoveFileAndURLCommands() throws {
    let env = try Env()
    try env.ff("add", ".", "--name", "P")
    FileManager.default.createFile(atPath: env.dir + "/README.md", contents: nil)
    try env.ff("file", "add", "P", "README.md")
    try env.ff("url", "add", "P", "https://example.com", "--label", "Site")
    var p = try env.store.load().projects[0]
    #expect(p.keyFiles == ["README.md"])
    #expect(p.urls == [ProjectURL(url: "https://example.com", label: "Site")])
    try env.ff("file", "remove", "P", "README.md")
    try env.ff("url", "remove", "P", "https://example.com")
    try env.ff("rename", "P", "Q")
    p = try env.store.load().projects[0]
    #expect(p.name == "Q" && p.keyFiles.isEmpty && p.urls.isEmpty)
    try env.ff("remove", "q")
    #expect(try env.store.load().projects.isEmpty)
}

@Test func repoCommands() throws {
    let env = try Env()
    for p in ["one/.git", "two/.git"] {
        try FileManager.default.createDirectory(atPath: env.dir + "/" + p, withIntermediateDirectories: true)
    }
    try env.ff("add", ".", "--name", "P")
    #expect(try env.ff("repo", "find", "P") == "Added 2 repositories.")
    try env.ff("repo", "remove", "P", "one")
    #expect(try env.store.load().projects[0].repos == ["two"])
    try env.ff("repo", "add", "P", "one")
    #expect(try env.store.load().projects[0].repos == ["two", "one"])
    #expect(throws: FFError.usage(CLI.usage)) { try env.ff("repo", "add", "P") }
}

@Test func projectWithoutFolderCommands() throws {
    let env = try Env()
    try env.ff("add", "--name", "Pair")
    try env.ff("add", ".", "--name", "Q")
    try env.ff("set-path", "Q", "--none")
    #expect(try env.ff("list") == "Pair\t(no folder)\nQ\t(no folder)")
    #expect(throws: FFError.noFolder("Pair")) { try env.ff("repo", "find", "Pair") }
}

@Test func activateAndDeactivate() throws {
    let env = try Env()
    try env.ff("add", ".", "--name", "P")
    #expect(try env.ff("list") == "P\t\(env.dir)")
    try env.ff("deactivate", "p")
    #expect(try env.ff("list") == "P\t\(env.dir)\t(inactive)")
    try env.ff("activate", "P")
    #expect(try env.store.load().projects[0].active)
}

@Test func notesCommands() throws {
    let env = try Env()
    try env.ff("add", "--name", "P")
    #expect(try env.ff("notes", "p") == "")
    try env.ff("notes", "P", "Ship it\nFriday")
    #expect(try env.ff("notes", "P") == "Ship it\nFriday")
    try env.ff("notes", "P", "--none")
    #expect(try env.ff("notes", "P") == "")
    #expect(throws: FFError.usage(CLI.usage)) { try env.ff("notes") }
    #expect(throws: FFError.usage(CLI.usage)) { try env.ff("notes", "P", "a", "b") }
    #expect(throws: FFError.usage(CLI.usage)) { try env.ff("notes", "P", "a", "--none") }
}

@Test func deckCommandsShowTheVaults() throws {
    let env = try Env()
    let vaults = Vaults(human: URL(fileURLWithPath: env.dir + "/FF Human"), claude: URL(fileURLWithPath: env.dir + "/FF Claude"))
    func deck(_ args: String...) throws -> String { try CLI.run(["deck"] + args, store: env.store, cwd: env.dir, vaults: vaults) }
    func write(_ text: String, _ path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }
    #expect(try deck("cards") == "No cards. The Deck makes its vaults the first time it starts.")
    try write("---\ntype: project\norder: 1\nstatus: paused\n---\n", vaults.human.path + "/Projects/Mine.md")
    try write("---\ntype: project\n---\n", vaults.claude.path + "/Projects/Mine.md")
    try write("---\ntype: project\n---\n", vaults.claude.path + "/Projects/News.md")
    try write("Questions", vaults.claude.path + "/Scheduled/News.md")
    try write("## Mine\n", vaults.claude.path + "/Themes/Space.md")
    try write("## Mine\n", vaults.claude.path + "/Themes/Art.md")
    #expect(try deck("cards") == "Mine\tyours and Claude\tpaused\nNews\tClaude\tactive")
    #expect(try deck("cards", "--json").contains("\"from\" : \"Claude\""))
    #expect(try deck("jobs") == "News\tprompt")
    #expect(try deck("repos") == "No repositories on the cards.")
    #expect(try deck("commits") == "No commits in the last 7 days.")
    #expect(try deck("commits", "30") == "No commits in the last 30 days.")
    #expect(throws: FFError.usage(CLI.usage)) { try deck("commits", "many") }
    #expect(try deck("stats") == "No commits or pushes in the last 7 days.")
    // Only a repository on GitHub has pull requests to count.
    #expect(Git.gitHubName(ofRemote: "https://github.com/someone/a-repo.git") == "someone/a-repo")
    #expect(Git.gitHubName(ofRemote: "git@github.com:someone/a.repo") == "someone/a.repo")
    #expect(Git.gitHubName(ofRemote: "https://gitlab.com/someone/a-repo.git") == nil)
    #expect(Git.gitHubName(ofRemote: "https://github.com.evil.example/someone/a-repo") == nil)
    // A script is a program in the owner's vault that may run. It wins over a prompt with its name.
    let scripts = vaults.human.path + "/Scripts"
    try FileManager.default.createDirectory(atPath: scripts, withIntermediateDirectories: true)
    for (file, mode) in [("Rain.sh", 0o755), ("Notes.txt", 0o644)] {
        try "x".write(toFile: scripts + "/" + file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: scripts + "/" + file)
    }
    #expect(try deck("jobs") == "News\tprompt\nRain\tscript")
    try "x".write(toFile: scripts + "/News.py", atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scripts + "/News.py")
    #expect(try deck("jobs") == "News\tscript\nRain\tscript")
    // One card: the owner's groups, then the AI's, with what each item opens.
    try write("---\nstatus: paused\npath: ~/x\n---\n## Links\n- [Site](https://example.com) the public one\n- plain\nA line.\n", vaults.human.path + "/Projects/Mine.md")
    try write("## Notes\nFrom the AI.\n", vaults.claude.path + "/Projects/Mine.md")
    #expect(try deck("card", "mine") == "Mine\tpaused\nfolder\t~/x\n## Links\n  Site\thttps://example.com\tthe public one\n  • plain\n  A line.\n## Notes  (from Claude)\n  From the AI.")
    #expect(try deck("card", "Mine", "--json").contains("\"target\" : \"https://example.com\""))
    #expect(throws: FFError.noSuchProject("None")) { try deck("card", "None") }
    #expect(try deck("folder") == vaults.human.path + "\n" + vaults.claude.path)

    // The theme: shown, changed by name in any case, and a name that is not a theme is refused.
    #expect(try deck("theme") == "Art\nSpace")
    #expect(try deck("theme", "space") == "")
    #expect(try deck("theme") == "Art\nSpace\t(current)")
    #expect(vaults.currentTheme() == "Space")
    #expect(throws: FFError.self) { try deck("theme", "Ocean") }
    #expect(throws: FFError.self) { try deck("job", "No such job") }
    #expect(throws: FFError.usage(CLI.usage)) { try deck("nothing") }
    // The project list is not touched by a Deck command.
    #expect(!FileManager.default.fileExists(atPath: env.store.url.path))
}

@Test func aChangedProjectChangesItsNoteToo() throws {
    let env = try Env()
    let fm = FileManager.default
    let vaults = Vaults(human: URL(fileURLWithPath: env.dir + "/FF Human"), claude: URL(fileURLWithPath: env.dir + "/FF Claude"))
    let notes = vaults.human.path + "/Projects"
    for folder in [notes, vaults.claude.path + "/Projects", vaults.claude.path + "/Themes", env.dir + "/work/docs", env.dir + "/Trash"] {
        try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }
    try "x".write(toFile: env.dir + "/work/docs/plan.md", atomically: true, encoding: .utf8)
    Vaults.moveToTrash = { try FileManager.default.moveItem(at: $0, to: $0.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Trash/" + $0.lastPathComponent)) }
    // The project list is the notes. The owner at a terminal may change them; an AI session may only read them.
    let list = ConfigStore(vaults: vaults, mayWriteOwner: true)
    @discardableResult func owner(_ args: String...) throws -> String { try CLI.run(args, store: list, cwd: env.dir) }
    func ai(_ args: String...) throws -> String { try CLI.run(args, store: ConfigStore(vaults: vaults, mayWriteOwner: false), cwd: env.dir) }
    func text(_ name: String, in vault: URL? = nil) throws -> String { try String(contentsOfFile: (vault?.path ?? vaults.human.path) + "/Projects/\(name).md", encoding: .utf8) }

    // A new project gets a note, with its id and its folder.
    try owner("add", "work", "--name", "Work")
    let id = try list.load().projects[0].id
    let head = "---\ntype: project\nid: \(id.uuidString)\nstatus: active\norder: 1\npath: \(VaultSetup.tilde(env.dir + "/work"))\n---\n"
    #expect(try text("Work") == head)

    // Each change is the same small change in the note. Text the owner wrote in the note stays.
    try (try text("Work") + "My own line.\n").write(toFile: notes + "/Work.md", atomically: true, encoding: .utf8)
    try owner("file", "add", "Work", "work/docs/plan.md")
    try owner("url", "add", "Work", "https://example.com/a b", "--label", "Board")
    try owner("notes", "Work", "Line one.\n# A heading")
    try owner("deactivate", "Work")
    let fileLink = VaultSetup.fileLink(env.dir + "/work/docs/plan.md")
    #expect(try text("Work") == head.replacingOccurrences(of: "status: active", with: "status: paused")
        + "My own line.\n## Files\n- [docs/plan.md](\(fileLink))\n## Links\n- [Board](https://example.com/a%20b)\n## Notes\nLine one.\n### A heading\n")
    try owner("file", "remove", "Work", "work/docs/plan.md")
    try owner("url", "remove", "Work", "https://example.com/a b")
    try owner("notes", "Work", "--none")
    try owner("activate", "Work")
    try owner("set-path", "Work", "--none")
    #expect(try text("Work") == "---\ntype: project\nid: \(id.uuidString)\nstatus: active\norder: 1\n---\nMy own line.\n## Files\n## Links\n")

    // An AI session may not change the owner's note: nothing changes, also not the project list.
    let before = try text("Work"), listBefore = try list.load()
    #expect(throws: FFError.ownerOnly) { try ai("url", "add", "Work", "https://example.com") }
    #expect(throws: FFError.ownerOnly) { try ai("rename", "Work", "Other") }
    #expect(throws: FFError.ownerOnly) { try ai("add", "--name", "From an AI") }
    #expect(try text("Work") == before && list.load() == listBefore)
    #expect(try ai("list").hasPrefix("Work"))

    // With --claude it changes only the AI's note of the card.
    #expect(try ai("url", "add", "Work", "https://example.com/x", "--label", "A link", "--claude") == "")
    #expect(try ai("file", "add", "work", "work/docs/plan.md", "--claude") == "")
    #expect(try ai("notes", "Work", "From me.", "--claude") == "")
    #expect(try text("Work", in: vaults.claude) == "---\ntype: project\n---\n## Links\n- [A link](https://example.com/x)\n## Files\n- [plan.md](\(fileLink))\n## Notes\nFrom me.\n")
    #expect(try ai("notes", "Work", "--claude") == "From me.")
    #expect(try ai("url", "remove", "Work", "https://example.com/x", "--claude") == "")
    #expect(throws: FFError.noSuchProject("Nothing")) { try ai("url", "add", "Nothing", "https://example.com", "--claude") }
    #expect(throws: FFError.usage(CLI.usage)) { try ai("rename", "Work", "Other", "--claude") }
    #expect(try text("Work") == before && list.load() == listBefore)

    // A new name: the note, the AI's note and the theme's group all get it. The id stays.
    try "## Work\n![p](a.jpg)\n\n## Else\n".write(toFile: vaults.claude.path + "/Themes/Art.md", atomically: true, encoding: .utf8)
    try owner("rename", "Work", "Play: time")
    #expect(!fm.fileExists(atPath: notes + "/Work.md") && fm.fileExists(atPath: vaults.claude.path + "/Projects/Play- time.md"))
    #expect(try text("Play- time").contains("id: \(id.uuidString)"))
    #expect(try String(contentsOfFile: vaults.claude.path + "/Themes/Art.md", encoding: .utf8) == "## Play- time\n![p](a.jpg)\n\n## Else\n")

    // The project's name is its note's file name, so a character that a file name cannot have is "-".
    #expect(try list.load().projects.map(\.name) == ["Play- time"])

    // A removed project: its note goes to the Trash, not away.
    try owner("remove", "Play- time")
    #expect(!fm.fileExists(atPath: notes + "/Play- time.md") && fm.fileExists(atPath: env.dir + "/Trash/Play- time.md"))
    #expect(try list.load().projects.isEmpty)
}
