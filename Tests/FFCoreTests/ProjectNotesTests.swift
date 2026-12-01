import Foundation
import Testing
@testable import FFCore

/// Two new vaults in a temporary folder, with the trash in that folder too.
private func vaultsForTest() throws -> (vaults: Vaults, root: String) {
    let root = NSTemporaryDirectory() + UUID().uuidString
    let vaults = Vaults(human: URL(fileURLWithPath: root + "/FF Human"), claude: URL(fileURLWithPath: root + "/FF Claude"))
    for folder in [vaults.human.path + "/Projects", vaults.claude.path + "/Projects", vaults.claude.path + "/Themes", root + "/Trash", root + "/work/docs", root + "/work/code/.git"] {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }
    try "x".write(toFile: root + "/work/docs/plan.md", atomically: true, encoding: .utf8)
    // The tests run at the same time and this is one value for all of them: it finds the trash from the note's own place.
    Vaults.moveToTrash = { try FileManager.default.moveItem(at: $0, to: $0.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Trash/" + $0.lastPathComponent)) }
    return (vaults, root)
}

@Test func aNoteIsAProject() throws {
    let (_, root) = try vaultsForTest()
    let id = UUID()
    let project = Vaults.project(named: "Work", markdown: """
        ---
        type: project
        id: \(id.uuidString)
        status: paused
        order: 3
        path: \(root)/work
        ---
        My own line.

        ## Files
        - [Plan](file://\(root)/work/docs/plan.md)
        - [Elsewhere](file:///tmp/not%20here.txt) a file in another place
        - plain words

        ## Code
        - [code](file://\(root)/work/code)

        ## Links
        - [Board](https://example.com/board)
        - https://example.com/bare
        - [[A note in this vault]]

        ## Notes
        Line one.
        ### A heading

        Line three.

        """)
    #expect(project.id == id && project.name == "Work" && project.path == root + "/work" && !project.active)
    // A path inside the project folder is kept from that folder. A repository is one in any group.
    #expect(project.keyFiles == ["docs/plan.md", "/tmp/not here.txt"])
    #expect(project.repos == ["code"])
    #expect(project.urls == [ProjectURL(url: "https://example.com/board", label: "Board"), ProjectURL(url: "https://example.com/bare")])
    #expect(project.notes == "Line one.\n# A heading\n\nLine three.")

    // A plain note is an active project with no folder. It has the same id each time.
    let plain = Vaults.project(named: "Plain", markdown: "Some words.\n")
    #expect(plain.active && plain.path == nil && plain.notes == nil && plain.keyFiles.isEmpty && plain.urls.isEmpty)
    #expect(plain.id == Vaults.project(named: "plain", markdown: "").id && plain.id != Vaults.project(named: "Other", markdown: "").id)
    #expect(!Vaults.project(named: "Done", markdown: "---\nstatus: completed\n---\n").active)
}

@Test func theListIsTheNotes() throws {
    let (vaults, root) = try vaultsForTest()
    let notes = vaults.human.path + "/Projects"
    func text(_ name: String) throws -> String { try String(contentsOfFile: notes + "/\(name).md", encoding: .utf8) }
    func change(_ edit: (inout [Project]) -> Void) throws {
        let before = vaults.projects()
        var after = before
        edit(&after)
        try vaults.apply(from: before, to: after, mayWriteOwner: true)
    }

    // New projects get notes. What is read back is what was written.
    let work = Project(name: "Work", path: root + "/work", keyFiles: ["docs/plan.md"], urls: [ProjectURL(url: "https://example.com/a b", label: "Board")],
                       repos: ["code"], notes: "Line one.\n# A heading")
    let play = Project(name: "Play", path: nil, active: false)
    try change { $0 = [work, play] }
    var expected = work
    expected.urls = [ProjectURL(url: "https://example.com/a%20b", label: "Board")]
    #expect(vaults.projects() == [expected, play])

    // Text that the owner wrote in a note stays through every change, and so does a group the list does not know.
    try (try text("Work") + "\n## My own group\nMy own line.\n").write(toFile: notes + "/Work.md", atomically: true, encoding: .utf8)
    try change { $0[0].urls.append(ProjectURL(url: "https://example.org", label: "Site")); $0[0].keyFiles = []; $0[0].active = false }
    #expect(try text("Work").contains("## My own group\nMy own line.") && text("Work").contains("- [Site](https://example.org)"))
    #expect(vaults.projects()[0].keyFiles.isEmpty && !vaults.projects()[0].active && vaults.projects()[0].urls.count == 2)

    // An item goes out of the group where the owner put it, not only out of the group with the usual name.
    try (try text("Work")).replacingOccurrences(of: "## Repos", with: "## Code").write(toFile: notes + "/Work.md", atomically: true, encoding: .utf8)
    #expect(vaults.projects()[0].repos == ["code"])
    try change { $0[0].repos = [] }
    #expect(try vaults.projects()[0].repos.isEmpty && text("Work").contains("## Code"))

    // A new order gives every note its place. The order of the list is the order of the notes.
    try change { $0 = [$0[1], $0[0]] }
    #expect(vaults.projects().map(\.name) == ["Play", "Work"])
    #expect(try text("Play").contains("order: 1") && text("Work").contains("order: 2"))

    // Only the owner, or an app of the owner's, changes a note. Reading is for all.
    let before = vaults.projects()
    var renamed = before
    renamed[0].name = "Rest"
    #expect(throws: FFError.ownerOnly) { try vaults.apply(from: before, to: renamed, mayWriteOwner: false) }
    #expect(vaults.projects() == before)
    try vaults.apply(from: before, to: before, mayWriteOwner: false)

    // A new name is a new file name, with the same id. A removed project's note goes to the trash.
    try change { $0[0].name = "Rest" }
    #expect(vaults.projects().map(\.name) == ["Rest", "Work"] && vaults.projects()[0].id == play.id)
    try change { $0.removeLast() }
    #expect(vaults.projects().map(\.name) == ["Rest"] && FileManager.default.fileExists(atPath: root + "/Trash/Work.md"))
}

@Test func aNewNameRenamesTheApplicationFile() throws {
    let (vaults, _) = try vaultsForTest()
    let notes = vaults.human.appendingPathComponent("Projects"), applications = vaults.human.appendingPathComponent("Applications")
    try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
    for name in ["Work", "Play", "Stay"] {
        try "---\ntype: project\n---\n".write(to: notes.appendingPathComponent(name + ".md"), atomically: true, encoding: .utf8)
    }
    // "work.md" has other letter case than its project. "Moved.md" has the new name of "Stay", and is there already.
    for (name, text) in [("work.md", "w"), ("Play.md", "p"), ("Stay.md", "s"), ("Moved.md", "kept")] {
        try text.write(to: applications.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    let before = vaults.projects()
    var after = before
    after[after.firstIndex { $0.name == "Work" }!].name = "Rest"
    after[after.firstIndex { $0.name == "Stay" }!].name = "Moved"
    after.removeAll { $0.name == "Play" }
    try vaults.apply(from: before, to: after, mayWriteOwner: true)
    func text(_ name: String) -> String? { try? String(contentsOf: applications.appendingPathComponent(name), encoding: .utf8) }
    #expect(text("Rest.md") == "w" && text("work.md") == nil)
    // A removed project's application file stays.
    #expect(text("Play.md") == "p")
    // A new name never replaces an application file that is there.
    #expect(text("Moved.md") == "kept" && text("Stay.md") == "s")
}
