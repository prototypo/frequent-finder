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
    // A word that is no app of the Deck is the name of a real app.
    #expect(unknown.apps == [.left: .real("sidebar"), .down: .board] && unknown.messages.isEmpty)
}

@Test func aWordThatIsNoDeckAppIsARealApp() {
    let layout = ApplicationLayout(project: file("Alpha", "---\nleft: board\nright: Safari\nright window: own\n---"), standard: nil)
    #expect(layout.apps == [.left: .board, .right: .real("Safari")])
    #expect(layout.messages.isEmpty && layout.setBy == "Applications/Alpha")
    #expect(layout.ordered == [.board, .real("Safari"), .terminal, .web])
    #expect(DeckApp.real("Safari") == .real("safari") && DeckApp.real("Safari").isReal && !DeckApp.web.isReal)
}

@Test func aRealAppThatIsNotOnThisMac() {
    let layout = ApplicationLayout(project: file("Alpha", "---\nleft: board\nright: Safarii\n---"), standard: nil, isOnThisMac: { _ in false })
    #expect(layout.apps == [.left: .board])
    #expect(layout.messages == ["Applications/Alpha.md: no app with the name “Safarii” is on this Mac, so `right` is empty. The words for the Deck's own apps are board, terminal, web and none."])
}

@Test func theWindowWord() {
    let shared = ApplicationLayout(project: file("Alpha", "---\nright: Slack\nright window: shared\n---"), standard: nil)
    #expect(shared.apps.isEmpty)
    #expect(shared.messages == ["Applications/Alpha.md: “shared” is not a word for `right window`. The word is own. `right` is empty."])
    // The word in a different letter case, and a Deck app with the property: no message.
    let fine = ApplicationLayout(project: file("Alpha", "---\nleft: board\nleft window: shared\nright: Slack\nright window: OWN\n---"), standard: nil)
    #expect(fine.apps == [.left: .board, .right: .real("Slack")] && fine.messages.isEmpty)
}

@Test func aRealAppInTwoPositions() {
    let layout = ApplicationLayout(project: file("Alpha", "---\nleft: Safari\nright: safari\n---"), standard: nil)
    #expect(layout.apps == [.left: .real("Safari")])
    #expect(layout.messages == ["Applications/Alpha.md: safari is in two positions. It stays at `left`, and `right` is empty."])
}

@Test func theWordsOfTodayWin() {
    let layout = ApplicationLayout(project: file("Alpha", "---\nleft: TERMINAL\ndown: Terminal.app\n---"), standard: nil)
    #expect(layout.apps == [.left: .terminal, .down: .real("Terminal.app")])
}

@Test func whichFileSetsThePositions() {
    #expect(ApplicationLayout(project: nil, standard: nil).setBy == nil)
    let standard = file("Default", "---\nright: web\n---")
    #expect(ApplicationLayout(project: file("Alpha", "Own text."), standard: standard).setBy == "Applications/Default")
}

@Test func movesFromARealApp() {
    // The file changed while the window showed, and the app has no position now: Shift-up still goes back.
    let layout = ApplicationLayout(apps: [.left: .board])
    #expect(layout.place(after: .up, from: .app(.real("Safari"))) == .card)
    #expect(layout.place(after: .left, from: .app(.real("Safari"))) == .app(.real("Safari")))
    #expect(ApplicationLayout(apps: [.right: .real("Safari")]).place(after: .right, from: .card) == .app(.real("safari")))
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

@Test func whereARowOpens() {
    let ids = ["safari": "com.apple.Safari", "iterm": "com.googlecode.iterm2"]
    let id: (String) -> String? = { ids[$0.lowercased()] }
    let both = ApplicationLayout(apps: [.left: .web, .right: .real("Safari")], setBy: "Applications/Alpha")
    // A real app at a position comes before the web card.
    #expect(both.target(openerID: "com.apple.safari", isWebLink: true, bundleID: id) == .window(.real("Safari")))
    #expect(both.target(openerID: "org.mozilla.firefox", isWebLink: true, bundleID: id) == .webCard)
    #expect(both.target(openerID: "com.apple.TextEdit", isWebLink: false, bundleID: id) == .outside)
    #expect(both.target(openerID: nil, isWebLink: false, bundleID: id) == .outside)
    // The Deck's own layout is set by no file: a link opens outside, as before.
    #expect(ApplicationLayout().target(openerID: "com.apple.Safari", isWebLink: true, bundleID: id) == .outside)
    // A file with no web position.
    #expect(ApplicationLayout(apps: [.left: .board], setBy: "Applications/Default").target(openerID: nil, isWebLink: true, bundleID: id) == .outside)
}

@Test func theShiftArrowsThatLeaveAWebPage() {
    #expect(BelowMove.up.leavesPage(below: .app(.web), onProjects: true))
    #expect(BelowMove.down.leavesPage(below: nil, onProjects: false))
    #expect(!BelowMove.up.leavesPage(below: nil, onProjects: false))
    #expect(!BelowMove.down.leavesPage(below: .app(.web), onProjects: true))
    #expect(!BelowMove.left.leavesPage(below: .app(.web), onProjects: true) && !BelowMove.right.leavesPage(below: nil, onProjects: false))
}
