# The Application Card Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One step below each project card, the Deck shows an application card with three positions (left, right, down); a Markdown file in the owner's vault says which of the apps `board`, `terminal` and `web` is in each.

**Architecture:** `FFCore` gets a pure reader for the files and a pure function for the Shift-arrow moves; both have unit tests. In `FFDeck`, one value `below` replaces the three stored flags `showsBoard`, `showsTerminal` and `showsLinks`, which become computed from it. The board, the terminal and the web card keep their views and their code; only where they sit and how the owner gets to them changes.

**Tech Stack:** Swift 6 toolchain in Swift 5 language mode, SwiftUI and AppKit, Swift Testing (`import Testing`, `@Test`, `#expect`), Swift Package Manager. No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-01-application-card-design.md`. Read it first. This plan does not repeat its tables.

## Global Constraints

- No new outside dependency.
- **Never write to the owner's vault `FF Human`**, with any tool. Unit tests use `makeTempDir()` from `Tests/FFCoreTests/Helpers.swift`. A run of the Deck uses scratch vaults only; see "Trial run" at the end.
- **Never show the Deck's overlay on the owner's screen.** A run of the Deck is a trial run, with all three guards of "Trial run".
- The Deck reads `Applications/` from `vaults.human` only. No code path reads `vaults.claude/Applications`.
- The Deck never writes a file in `Applications/` and never makes that folder. The one exception is the rename in Task 2, which runs only after the `mayWriteOwner` guard that is there.
- Comments in the code follow the repository's style: short plain sentences that say what is true and why.
- `FFDeck` is an executable target with no test target. Logic that needs a unit test goes in `FFCore`.
- Each commit message is one plain sentence in the style of `git log`, then a body when it helps.

## Review Focus

1. **The application file cannot be read** (an online-only Dropbox file, or a folder with that name): the project uses the default file, or the Deck's own layout, and the card says which file could not be read. No crash, no card without positions. Test: Task 1, `applicationFileThatCannotBeRead`.
2. **The owner changes the file while an app shows, and the app loses its position:** the app stays on the screen and Shift-up goes to the application card. Test: Task 1, `movesBelowAProjectCard` (the `.app(.web)` case with a layout that has no `web`).
3. **A held key:** Shift-down held on a project card must stop on the application card, not run on into the down app and start a shell. Test: Task 3, trial-run step with `isARepeat`.
4. **The card list changes while the application card or an app shows** (a project note is removed or renamed in Obsidian): when the middle card is no longer a project card, `below` is nil. Test: Task 3, trial-run step that removes the scratch note.
5. **A project name with characters that a file name cannot have, or with other letter case** ("A/B" is the file `A-B.md`; "alpha" finds `Alpha.md`): the project finds its file. Test: Task 1, `applicationFileIsFoundByTheNoteRule`.

---

## File Structure

| File | What it is for |
|---|---|
| `Sources/FFCore/Applications.swift` (new) | The apps, the positions, the layout read from the files, the moves between places. Pure but for one `Vaults` function that reads the two files. |
| `Tests/FFCoreTests/ApplicationsTests.swift` (new) | Unit tests of the above. |
| `Sources/FFCore/ProjectNotes.swift` | A project's new name also renames its application file. |
| `Sources/FFDeck/DeckModel.swift` | The value `below`, the layouts, the rows of the application card. |
| `Sources/FFDeck/DeckBoard.swift`, `TerminalView.swift`, `WebCard.swift` | Each app's show and hide functions use `below`. |
| `Sources/FFDeck/main.swift` | The keys. |
| `Sources/FFDeck/ApplicationCard.swift` (new) | The view of the application card. |
| `Sources/FFDeck/CarouselView.swift`, `BoardView.swift` | Where each view sits, the tab below a project card, the hint lines. |
| `Sources/FFDeck/LightboxView.swift` | The application card and the apps in the Lightbox. |
| `README.md` | How the owner writes the files. |

---

### Task 1: The layout and the moves, in FFCore

**Files:**
- Create: `Sources/FFCore/Applications.swift`
- Test: `Tests/FFCoreTests/ApplicationsTests.swift`

**Interfaces:**
- Consumes: `ProjectNote(markdown:)` with `.properties` and `.sections`; `NoteSection`; `VaultSetup.fileName(for:)`; `Vaults.human`.
- Produces:

```swift
public enum DeckApp: String, CaseIterable, Sendable { case board, terminal, web }
/// In the order that decides a clash and the order of the Lightbox.
public enum AppPosition: String, CaseIterable, Sendable { case left, down, right }
/// What shows below a project card: its application card, or one app.
public enum Below: Equatable, Sendable { case card, app(DeckApp) }
/// A Shift-arrow.
public enum BelowMove: Sendable { case up, left, right, down }

public struct ApplicationLayout: Equatable, Sendable {
    public var apps: [AppPosition: DeckApp]
    public var sections: [NoteSection]          // the card's text
    public var messages: [String]               // what the card must tell the owner
    public var file: String?                    // "Applications/Alpha": what key E opens. Nil with no file.
    public static let standard: [AppPosition: DeckApp]   // left: board, right: web, down: terminal
    public init(apps: [AppPosition: DeckApp] = ApplicationLayout.standard, sections: [NoteSection] = [], messages: [String] = [], file: String? = nil)
    /// From the texts of the project's file and the default file. `file` is as in the property above.
    public init(project: (file: String, markdown: String)?, standard: (file: String, markdown: String)?)
    public func position(of app: DeckApp) -> AppPosition?
    /// The apps with a position in the order left, down, right; then the others in the order board, terminal, web.
    public var ordered: [DeckApp]
    /// The place after a Shift-arrow. Nil is the project card. The same place when the key does nothing.
    public func place(after move: BelowMove, from place: Below?) -> Below?
}
extension Vaults {
    /// Reads `Applications/` of the owner's vault only. Call off the main thread.
    public func applicationLayout(for project: String) -> ApplicationLayout
}
```

- [ ] **Step 1: Write the failing tests** in `Tests/FFCoreTests/ApplicationsTests.swift`

```swift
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
```

- [ ] **Step 2: Run the tests; they must fail to build**

Run: `swift test --filter ApplicationsTests 2>&1 | tail -5`
Expected: a compile error, "cannot find 'ApplicationLayout' in scope".

- [ ] **Step 3: Write `Sources/FFCore/Applications.swift`** with the types of the Interfaces block.

The rules that the signatures do not say, from the spec's "The file":
- The source of the positions is the first of the project's file and the default file whose note has one or more of the properties `left`, `right`, `down`. With none, the positions are `ApplicationLayout.standard`.
- In that source: a property that is not there, and the word `none`, make the position empty. Words are compared in lower case. An unknown word makes the position empty and adds one message that names the word and the file with `.md`.
- A clash is settled in the order of `AppPosition.allCases`; each losing position adds one message that names the file with `.md`.
- `sections` are the project's file's when there is one, else the default file's. `file` is the same choice.
- `Vaults.applicationLayout(for:)` lists `human/Applications`, takes the `.md` file whose name without the extension is `VaultSetup.fileName(for: project)` with no regard to letter case, and the one named `Default` the same way. A file that is there and cannot be read counts as not there, and adds a message that names it.

- [ ] **Step 4: Run the tests; they must pass**

Run: `swift test --filter ApplicationsTests 2>&1 | tail -5`
Expected: 7 tests passed.

- [ ] **Step 5: Commit**

```bash
git add Sources/FFCore/Applications.swift Tests/FFCoreTests/ApplicationsTests.swift
git commit -m "Read a project's application file: which app is in which position"
```

---

### Task 2: A project's new name renames its application file

**Files:**
- Modify: `Sources/FFCore/ProjectNotes.swift` (the end of `change(_:from:to:order:)`, after the AI's note is renamed)
- Test: `Tests/FFCoreTests/ProjectNotesTests.swift`

**Interfaces:**
- Consumes: `Vaults.apply(from:to:mayWriteOwner:)`, as it is.
- Produces: nothing new.

- [ ] **Step 1: Write the failing test** at the end of `ProjectNotesTests.swift`. It uses that file's `vaultsForTest()`.

```swift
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
```

- [ ] **Step 2: Run; it must fail**

Run: `swift test --filter aNewNameRenamesTheApplicationFile 2>&1 | tail -5`
Expected: the first `#expect` fails: `Rest.md` is not there.

- [ ] **Step 3: Make the rename.** In `change`, after the AI's note moves: find the `.md` file in `human/Applications` whose name is `was`, with no regard to letter case, and move it to `<name>.md`. Use `try?`, as the AI's note does: `moveItem` does not replace a file that is there, and a failed rename must not fail the project's change.

- [ ] **Step 4: Run; it must pass**, and the whole suite too

Run: `swift test 2>&1 | tail -3`
Expected: all tests passed.

- [ ] **Step 5: Commit**

```bash
git add Sources/FFCore/ProjectNotes.swift Tests/FFCoreTests/ProjectNotesTests.swift
git commit -m "Give a project's application file the project's new name"
```

---

### Task 3: The place below a project card, and the keys

After this task the Deck builds and every move works, but the application card is not drawn yet. Task 4 draws it.

**Files:**
- Modify: `Sources/FFDeck/DeckModel.swift`, `Sources/FFDeck/DeckBoard.swift`, `Sources/FFDeck/TerminalView.swift`, `Sources/FFDeck/WebCard.swift`, `Sources/FFDeck/main.swift`

**Interfaces:**
- Consumes: Task 1's `ApplicationLayout`, `Below`, `BelowMove`, `DeckApp`, `AppPosition`, `Vaults.applicationLayout(for:)`.
- Produces, on `DeckModel`:

```swift
var below: Below?                                   // nil: the cards show. Stored.
var showsBoard: Bool { get }                        // bigBoard || below == .app(.board). Computed now.
var showsTerminal: Bool { get }                     // below == .app(.terminal). Computed now.
var showsLinks: Bool { get }                        // below == .app(.web). Computed now.
func layout(of card: ProjectCard?) -> ApplicationLayout   // from a dictionary that reload() fills; ApplicationLayout() when not known
var applicationGroups: [CardGroup] { get }          // the middle project's application card text, with row numbers
func move(below move: BelowMove)                    // a Shift-arrow: layout.place(after:from:), then enter
func enter(_ place: Below?)                         // nil: the project card. .card: the application card. .app: show that app
func editApplications()                             // key E on the application card
```

- [ ] **Step 1: Replace the three stored flags with `below`.** Delete `var showsTerminal = false`, `var showsLinks = false` and `var showsBoard = false`; add the stored `below` and the three computed properties. Every place that set one of the flags now sets `below`; the build fails until all are done. The list, from `grep -n "showsBoard = \|showsLinks = \|showsTerminal = " Sources/FFDeck/*.swift`, with what each does after the change:

| Function | After the change |
|---|---|
| `showBoard()` | With a board: `bigBoard = false`, `below = .app(.board)`, first task chosen. With no board: `below = .card`, then `startBoard()`. |
| `showBigBoard()` | As today, but it does not change `below`: the Big Board has no position. |
| `closeBoard()` | The Big Board that came from a project's board: back to that board, as today. Any other Big Board: gone, `below` as it was. A project's board: `below = .card`. |
| `hideBoard()` | Closes the board's panels and the Big Board, as today. It no longer hides the terminal and no longer changes `below`. |
| `deleteBoard()` success | `below = .card`. |
| `reload()` when the shown board is gone (`DeckModel.swift:418`) | `below = .card`. |
| `showTerminal()` | The guard is `card.isProject` only: no board is needed. When the first tab cannot start: `below = .card`, and today's message stays. Else `below = .app(.terminal)` and the tab gets the keys. |
| `hideTerminal()` | `below = .card`, and the terminal view gives the keys back, as today. |
| `openLinks(all:)` (key W) | Its guard is `below == nil`. Where it set `showsLinks = true`: `below = .app(.web)`. |
| `hideLinks()`, `closeLinks()` | `below = .card` where they set `showsLinks = false`. |
| `go(to:)` | Ends with `below == nil`, all board panels closed, and no page and no terminal with the keys. |
| `leaveLightbox(to:)` | Only what keeps it building; Task 5 does the rest. |

- [ ] **Step 2: Add the new functions.**

- `enter(.card)`: only on a project card. A page or a terminal gives the keys back, the board's panels close, `below = .card`. The chosen row is the application card's first row; the project card's chosen row is kept and is back when `below` is nil again.
- `enter(.app(.board))` is `showBoard()`; `enter(.app(.terminal))` is `showTerminal()`.
- `enter(.app(.web))`: with a tab open for this project, `below = .app(.web)` and `loadWebPage()`. With none, it opens all the https links of the project's note as tabs, 9 at most, by the code of `openLinks(all: true)`. With no https link: today's message, and `below = .card`.
- `enter(nil)`: `below = nil`, with the same clean state as in `enter(.card)`.
- `rows` gives the rows of `applicationGroups` while `below == .card`. `activate()` then opens them as the owner's (`fromClaude` false).
- `reload()` reads `vaults.applicationLayout(for:)` for each project card, off the main thread with the cards. After a reload, when the middle card is not a project card, `below = nil`.
- `editApplications()`: opens `Vaults.obsidianURL(vault: vaults.human, file: layout.file)`. With no file: a message that names `Applications/<Project name>.md` and `Applications/Default.md`.

- [ ] **Step 3: Change the keys in `main.swift`,** by the spec's table "Where the owner can go".

- The general `switch`, `kVK_DownArrow` with Shift on the project level: `model.move(below: .down)` in place of `showBoard()` / `startBoard()`.
- A new block before the general `switch`, for `model.below == .card`. It returns for every key, so no key of a project card (W, B, R, Space, U, /) acts there: Left and Right with or without Shift, Shift-down and Shift-up go to `model.move(below:)`; Up and Down with no Shift go to `model.move(_:)`; Return to `activate()`; Esc to `hide()`; E to `editApplications()`; T to `nextTheme()`; L to `openLightbox()`.
- The board's block: Shift-down does nothing and returns true.
- **A key that changes the place ignores a repeat** (`event.isARepeat`): every call of `move(below:)`, and Shift-up in the terminal, the board and the link card.
- The sideways scroll: its guard also needs `model.below != .card`.

- [ ] **Step 4: Build, and run the unit tests**

Run: `swift build > .build/ff-build.log 2>&1; echo $?` then `swift test 2>&1 | tail -3`
Expected: `0`, and all tests passed. Then `grep -n "showsBoard = \|showsLinks = \|showsTerminal = " Sources/FFDeck/*.swift` prints nothing.

- [ ] **Step 5: Trial run** (see "Trial run"). The scratch project `Alpha` has a folder, one https link and no board; `Applications/Default.md` is the Deck's own layout written out. Send these keys and write `below` (and `boardSetup != nil`) to the log after each:

| Key | Expected log line |
|---|---|
| (start, on the card of `Alpha`) | `nil` |
| Shift-down | `card` |
| Shift-down, then the same key 3 times with `isARepeat` true | `app(terminal)` after the first; the repeats go to the shell and change nothing |
| Shift-up | `card` |
| Shift-down | `app(terminal)`, and `terminals["Alpha"]?.count` is 1: the shell from before, not a new one |
| Shift-up | `card` |
| Shift-up | `nil` |
| Shift-down held: one key, then 5 repeats | `card` after all six |
| Right (no Shift) | `app(web)` |
| Esc | `card` |
| Shift-left | `card`, and `boardSetup != nil` |
| Esc | `card`, and `boardSetup == nil` |
| W | `card` (key W does nothing here) |
| remove `Projects/Alpha.md` from the scratch vault, wait 2 s | `nil` |

- [ ] **Step 6: Take the trial-run code out, and commit**

Run: `grep -c FF_SNAP Sources/FFDeck/main.swift` — expected `0`.

```bash
git add Sources/FFDeck
git commit -m "Keep one value for what shows below a project card, and move by its application file"
```

---

### Task 4: Draw the application card

**Files:**
- Create: `Sources/FFDeck/ApplicationCard.swift`
- Modify: `Sources/FFDeck/CarouselView.swift` (the `ZStack` of `RootView`, lines 26-173), `Sources/FFDeck/BoardView.swift` (`BoardTab`, `NewBoardTab`, the board's hint line at 163-164), `Sources/FFDeck/TerminalView.swift:249`, `Sources/FFDeck/WebCard.swift:279`

**Interfaces:**
- Consumes: Task 3's `below`, `layout(of:)`, `applicationGroups`, `move(below:)`, `enter(_:)`, `editApplications()`; `DetailView`, `art(for:in:)` and the card styling of `CardView`.
- Produces: `struct ApplicationCard: View { let card: ProjectCard }`.

- [ ] **Step 1: Write `ApplicationCard`.** It is built as `CardView` is: the project's art, the same dimming, the project's name as the title, "Applications" in the corner capsule, and the gear button calls `editApplications()`. The body is `DetailView(groups: model.applicationGroups, ...)`. Below it:
  - each message of `layout.messages`, in the style of the red error text but inside the card;
  - one line with the three positions, as in the spec's drawing: `← <left app>`, `↓ <down app>`, `<right app> →`. The names are "Board", "Terminal", "Web". An empty position shows nothing in its place. A project with no board shows "Board: none yet". A click on a name goes to that app.

- [ ] **Step 2: Place the views in `RootView`.** `width` and `height` are the screen's, as the code has them.

| View | Where it is |
|---|---|
| The ring of cards | Out and unseen when `below != nil` or `bigBoard` is true (today: `showsBoard \|\| showsLinks`). |
| `ApplicationCard` | Built for a project card in the middle. In the middle when `below == .card`. Below the screen when `below` is nil. When an app shows, off the screen on the side opposite the app's side. Size as the board card: `width * 0.86` by `height * 0.8`. |
| `BoardCard`, `TerminalCard`, `LinkCard` | In the middle when its app shows. Else off the screen on its side: its position in `layout(of: model.card)`, or below when it has none. Left is `x: -width`, right is `x: width`, down is `y: height`. |
| `TerminalCard` | No longer inside `if let board`: a project with no board can have one. |
| `LinkCard` | Its `.transition(.move(edge:))` uses the edge of its side. |

Add `.animation(glide, value: model.below)`; the three lines for `showsBoard`, `showsTerminal` and `showsLinks` can go, because `below` covers them. Keep the one for `bigBoard`.

- [ ] **Step 3: Make the tab and the hints true.**
  - `BoardTab` keeps the columns' numbers; its "⇧↓ show" becomes "⇧↓ applications", and a click calls `model.enter(.card)`.
  - `NewBoardTab` no longer says that Shift-down makes a board. It says "⇧↓ applications", and keeps "U bring it back" for a deleted board.
  - The board's hint: "⇧↑ card     ⇧↓ terminal" becomes "⇧↑ applications".
  - The terminal's hint: "⇧↑ board" becomes "⇧↑ applications".
  - The link card's hint: "esc project card" becomes "esc applications".

- [ ] **Step 4: Build, then a trial run with pictures.** Write a PNG at each of these places and look at each one: the project card (the tab says "applications"); the application card with the default file's text and the line "← Board: none yet   ↓ Terminal   Web →"; the terminal; the web card; and the application card of a project whose file has `left: sidebar` (the message shows, the left place of the line is empty).

Expected: each picture shows one thing in the middle and nothing of another app. The pictures do not draw blur or the 3D turn of the side cards; that is a limit of the picture, not a fault.

- [ ] **Step 5: Take the trial-run code out, and commit**

```bash
git add Sources/FFDeck
git commit -m "Draw the application card, and bring each app in from its side"
```

---

### Task 5: The Lightbox, and the README

**Files:**
- Modify: `Sources/FFDeck/LightboxView.swift`, `README.md`

**Interfaces:**
- Consumes: Task 3's `below`, `enter(_:)`, `layout(of:)`; Task 1's `ApplicationLayout.ordered`.
- Produces: `struct LightboxChoice: Equatable { var index: Int; var below: Below? = nil }` in place of the fields `board`, `terminal` and `links`.

- [ ] **Step 1: Change `LightboxChoice` and the three functions that use it.**
  - `openLightbox()`: the choice is `(index, below)`; with the Big Board up, `below` is nil.
  - `lightboxStack(_:)` for a project card: the card; then `.card`; then each app of `layout(of: card).ordered` that is there. The board is there when `board(of: card) != nil`; the terminal when `openTerminals` has the card's name, with or without a board; the web card when `linkTabs` has the card's name.
  - `leaveLightbox(to:)`: `go(to: choice.index)`, then `enter(choice.below)` when it is not nil.

- [ ] **Step 2: Change the tiles.** Under each project's tile: a new small tile "Applications" (the height and style of the terminal's tile, symbol `square.grid.2x2`), then the tiles of the apps in the order of `ordered`. `terminalTile` no longer asks for a board. The heading becomes "Projects, with the applications of each".

- [ ] **Step 3: Write the README part.** A new section "The application card" after "The project list": the drawing of the cross from the spec, the file with its three properties and four words, the three places a position can come from, the keys table of the spec, and one line that the Deck reads these files only from the owner's vault and never writes them.

- [ ] **Step 4: Build, test, and a trial run**

Run: `swift build > .build/ff-build.log 2>&1; echo $?` and `swift test 2>&1 | tail -3`
Trial run: open a terminal for `Alpha`, press L, write a PNG, then send Down, Down, Return and log `below`.
Expected: the picture shows the tiles "Alpha", "Applications", "Terminal" in that order; the log says `app(terminal)`.

- [ ] **Step 5: Take the trial-run code out, and commit**

```bash
git add Sources/FFDeck/LightboxView.swift README.md
git commit -m "Show the application card and its apps in the Lightbox, and say in the README how to write the file"
```

---

## Trial run

How to run the Deck with no overlay on the owner's screen and no write to the owner's vault. Use it for every run of the Deck in this plan.

1. **Scratch files.** The two scratch vaults have names that no real vault has, such as `Scratch Human` and `Scratch Claude`: an `obsidian://` address has only the vault's name in it, and Obsidian finds the owner's real vault by that name. Make a temp folder with `Scratch Human/Projects/Alpha.md` (a `path:` to a temp folder that is there, one `https://example.com/` link), `Scratch Human/Applications/Default.md`, `Scratch Claude/`, and a real folder `Scratch Claude/Themes`. Set `FF_HUMAN_VAULT`, `FF_CLAUDE_VAULT`, `FF_DECK_CONFIG`, `FF_CONFIG`, `PMT_CONFIG` and `FF_DEVICE` to paths inside the temp folder.
2. **Temporary code.** Copy `Sources/FFDeck/main.swift` away first. In `applicationDidFinishLaunching`, just before `show()`: when `$FF_SNAP` is set, `panel.setFrame(NSScreen.screens[0].frame, display: false)`, `model.reload()`, wait 3 s, then do the steps (model calls, or made-up key events through `NSApp.sendEvent`), write the log lines, and for a picture `contentView.layoutSubtreeIfNeeded()`, `bitmapImageRepForCachingDisplay`, `cacheDisplay`, write the PNG. Then `NSApp.terminate(nil)` and `return`, so `show()` never runs. Helper functions in that block need `@MainActor`.
3. **The three guards.** Start the binary only when all three hold:
   - `swift build > log 2>&1; B=$?` and `$B` is 0. Never judge a build through a pipe to `grep`.
   - `strings .build/debug/FrequentFinderDeck | grep -q FF_SNAP`: the test code is in the binary, not only in the source.
   - A time limit: `FF_SNAP=1 perl -e 'alarm 60; exec @ARGV' .build/debug/FrequentFinderDeck`.
4. **Nothing outside the Deck.** A trial run never sends a key or a click that opens a thing outside the Deck: Return on a row, key E, the gear button, a link in a card's text. Each of them runs `open` on the owner's Mac. Check those paths by reading the code.
5. **After.** Copy `main.swift` back. `grep -c FF_SNAP Sources/FFDeck/main.swift` must print 0 before any commit.
