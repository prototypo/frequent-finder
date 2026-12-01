import Foundation
import Testing
@testable import FFCore

private func file(_ name: String, _ text: String) -> (file: String, markdown: String) { ("Applications/\(name)", text) }
private func write(_ text: String, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
}

@Test func layoutWithNoFileIsTheDecksOwn() {
    let layout = ApplicationLayout(project: nil, standard: nil)
    #expect(layout.apps == [.left: .board, .right: .web, .down: .terminal])
    #expect(layout.sections.isEmpty && layout.messages.isEmpty && layout.file == nil)
}

@Test func positionsComeFromOneFileAsASet() {
    let standard = file("Default", "---\nleft: terminal\nright: board\ndown: web\n---\nDefault text.")
    // The project's file has one of the three properties: it sets all three. The two others are empty.
    let own = ApplicationLayout(project: file("Alpha", "---\ndown: board\n---\nOwn text."), standard: standard)
    #expect(own.apps == [.down: .board])
    #expect(own.sections.first?.lines == [.text("Own text.")])
    #expect(own.file == "Applications/Alpha" && own.messages.isEmpty)
    // A file with none of the three gives only its text: the positions are the default file's.
    let textOnly = ApplicationLayout(project: file("Alpha", "Own text."), standard: standard)
    #expect(textOnly.apps == [.left: .terminal, .right: .board, .down: .web])
    #expect(textOnly.sections.first?.lines == [.text("Own text.")])
    // No file of its own: the default file's positions and text, and key E opens the default file.
    let none = ApplicationLayout(project: nil, standard: standard)
    #expect(none.apps == [.left: .terminal, .right: .board, .down: .web])
    #expect(none.sections.first?.lines == [.text("Default text.")] && none.file == "Applications/Default")
    // A project's file with no text shows no text, not the default file's.
    #expect(ApplicationLayout(project: file("Alpha", "---\nleft: web\n---"), standard: standard).sections.isEmpty)
}

@Test func wordsOfAPosition() {
    let layout = ApplicationLayout(project: file("Alpha", "---\nleft: \"WEB\"\nright: none\ndown: Terminal\n---\n"), standard: nil)
    #expect(layout.apps == [.left: .web, .down: .terminal] && layout.messages.isEmpty)
    let unknown = ApplicationLayout(project: file("Alpha", "---\nleft: sidebar\ndown: board\n---\n"), standard: nil)
    #expect(unknown.apps == [.down: .board])
    #expect(unknown.messages.count == 1 && unknown.messages[0].contains("sidebar") && unknown.messages[0].contains("Applications/Alpha.md"))
}

@Test func anAppInTwoPositions() {
    // The first counts, in the order left, down, right.
    let layout = ApplicationLayout(project: file("Alpha", "---\nright: board\ndown: board\nleft: web\n---\n"), standard: nil)
    #expect(layout.apps == [.left: .web, .down: .board])
    #expect(layout.messages.count == 1 && layout.messages[0].contains("Applications/Alpha.md"))
    #expect(layout.position(of: .board) == .down && layout.position(of: .terminal) == nil)
    #expect(layout.ordered == [.web, .board, .terminal])
}

@Test func movesBelowAProjectCard() {
    let layout = ApplicationLayout(apps: [.left: .board, .down: .terminal])
    #expect(layout.place(after: .down, from: nil) == .card)
    #expect(layout.place(after: .left, from: nil) == nil && layout.place(after: .up, from: nil) == nil)
    #expect(layout.place(after: .left, from: .card) == .app(.board))
    #expect(layout.place(after: .down, from: .card) == .app(.terminal))
    #expect(layout.place(after: .right, from: .card) == .card)          // an empty position
    #expect(layout.place(after: .up, from: .card) == nil)
    #expect(layout.place(after: .up, from: .app(.board)) == .card)
    #expect(layout.place(after: .down, from: .app(.board)) == .app(.board))   // no way from the board to the terminal
    #expect(layout.place(after: .right, from: .app(.board)) == .app(.board))
    // An app that shows with no position (key W, a task link): Shift-up still goes to the application card.
    #expect(layout.place(after: .up, from: .app(.web)) == .card)
}

@Test func applicationFileIsFoundByTheNoteRule() throws {
    let root = URL(fileURLWithPath: try makeTempDir())
    let vaults = Vaults(human: root.appendingPathComponent("FF Human"), claude: root.appendingPathComponent("FF Claude"))
    #expect(vaults.applicationLayout(for: "Alpha") == ApplicationLayout())          // no `Applications` folder
    try write("---\nleft: web\n---\n", vaults.human.appendingPathComponent("Applications/A-B.md"))
    try write("---\ndown: board\n---\n", vaults.human.appendingPathComponent("Applications/Default.md"))
    // The AI's vault never counts.
    try write("---\nleft: terminal\n---\n", vaults.claude.appendingPathComponent("Applications/Gamma.md"))
    #expect(vaults.applicationLayout(for: "A/B").apps == [.left: .web])
    #expect(vaults.applicationLayout(for: "a/b").file == "Applications/A-B")
    #expect(vaults.applicationLayout(for: "Gamma").apps == [.down: .board])
    #expect(vaults.applicationLayout(for: "Gamma").file == "Applications/Default")
}

@Test func applicationFileThatCannotBeRead() throws {
    let root = URL(fileURLWithPath: try makeTempDir())
    let vaults = Vaults(human: root.appendingPathComponent("FF Human"), claude: root.appendingPathComponent("FF Claude"))
    // A folder with the file's name cannot be read as text.
    try FileManager.default.createDirectory(at: vaults.human.appendingPathComponent("Applications/Alpha.md"), withIntermediateDirectories: true)
    let layout = vaults.applicationLayout(for: "Alpha")
    #expect(layout.apps == ApplicationLayout.standard)
    #expect(layout.messages.count == 1 && layout.messages[0].contains("Applications/Alpha.md"))
}

@Test func aHeldKeyStopsAtANewPlace() {
    var gate = RepeatGate()
    // `drops` changes the gate, so each answer is taken first and checked after.
    var drops = [gate.drops(isRepeat: false)]
    // A held key repeats as usual while the owner is in the same place.
    drops.append(gate.drops(isRepeat: true))
    gate.placeChanged()
    drops.append(gate.drops(isRepeat: true))
    drops.append(gate.drops(isRepeat: true))
    // A new press opens the gate again.
    drops.append(gate.drops(isRepeat: false))
    drops.append(gate.drops(isRepeat: true))
    #expect(drops == [false, false, true, true, false, false])
}
