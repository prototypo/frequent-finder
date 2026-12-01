# The Window Card, Stage 1 — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A position of a project's application card can hold a real app of the Mac; the Deck makes one window of that app for the project, puts it in the card's place, is the background behind it, and Shift-up goes back.

**Architecture:** `FFCore` gets the pure parts, each with unit tests: a real app in the layout, the lookup of an app by its name, the choice of where a row opens, and the frame of the real window. `FFDeck` gets one file for the Accessibility calls (`RealWindows.swift`) and one for the window card (`WindowCard.swift`); `main.swift` gives the overlay a second level and a second hot key. The model keeps its one value `below`; a real app is one more `DeckApp`.

**Tech Stack:** Swift 6 toolchain in Swift 5 language mode, SwiftUI, AppKit, the Accessibility API (`ApplicationServices`), Carbon hot keys, Swift Testing, Swift Package Manager. No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-01-window-card-design.md`. Read it first; this plan does not repeat its tables. The five test scripts that it names are on the branch `prototype/window-card`: read one with `git show prototype/window-card:scripts/<name>`. They are the worked examples for every Accessibility call in this plan.

## Global Constraints

- No new outside dependency. Only public functions of macOS (no `_AXUIElementGetWindow`).
- **Never write to the owner's vault `FF Human`**, with any tool. Unit tests use `makeTempDir()` from `Tests/FFCoreTests/Helpers.swift`.
- **Never show the Deck's overlay on the owner's screen.** A run of the Deck is a trial run by the rules of "Trial run" at the end.
- **The Deck never closes a window and never hides a window.** It moves only the project's window of the position that shows.
- The name of a real app comes from `vaults.human/Applications` only.
- The Deck takes Shift-up from other apps only while a window card shows and the app of that card is the front app.
- What needs the real screen and real apps is checked by the owner, by hand, at the two gates. A task that ends with a gate **stops there**: hand the list to the owner and do not start the next task before the owner reports.
- `FFDeck` has no test target. Logic that needs a unit test goes in `FFCore`.
- Comments follow the repository's style: short plain sentences that say what is true and why. A shortcut with a known limit gets a `// ponytail:` comment.
- Each commit message is one plain sentence in the style of `git log`, then a body when it helps.

## Review Focus

1. **A name in the file that is a path** (`right: ../../bin/sh`, `right: /bin/sh`): it is no app; the position is empty and the card says so. Test: Task 2, `realAppsAreFoundInTheAppFolders`.
2. **The owner's file changes while a window card shows, and the app loses its position:** the window stays, Shift-up goes to the application card, and the Deck forgets the window. Test: Task 2, `movesFromARealApp`; Gate B, line 9.
3. **The app quits while a window card shows, or while the Deck waits for its window:** the application card shows and the Deck has the keys. No state with no way back. Check: Gate B, lines 6 and 7.
4. **Two projects have a window of one app in the same place:** the Deck moves and raises only the window of the project that shows. Check: Gate B, line 10.
5. **A held Shift-up from a real app:** one step, to the application card; it does not run on to the project card. Check: Gate A, line 6.

---

## File Structure

| File | What it is for |
|---|---|
| `scripts/make-app.sh` | Signs with an "Apple Development" identity when the Mac has one. |
| `Sources/FFCore/Applications.swift` | `DeckApp.real`, the `window` word, `setBy`, where a row opens, which Shift-arrow leaves a web page. |
| `Sources/FFCore/RealApps.swift` (new) | Finds an app by its name in the app folders. The frame of a real window on a screen. |
| `Tests/FFCoreTests/ApplicationsTests.swift`, `Tests/FFCoreTests/RealAppsTests.swift` (new) | Unit tests of the two files above. |
| `Sources/FFDeck/RealWindows.swift` (new) | Every Accessibility call: the permission, the windows of an app, "New Window", place, raise. Nothing else in the Deck calls `AX…`. |
| `Sources/FFDeck/WindowCard.swift` (new) | The model's part (show, leave, gone, the windows it holds) and the view of the window card. |
| `Sources/FFDeck/main.swift` | The overlay's two levels, the rule for "the Deck hides when it loses the keys", the Shift-up hot key, the Shift-arrows of a web page. |
| `Sources/FFDeck/DeckModel.swift`, `ApplicationCard.swift`, `CarouselView.swift`, `WebCard.swift`, `LightboxView.swift` | Small changes: one more case of `DeckApp`, the row's target, the hint lines. |
| `README.md` | How to write a real app in the file, the permission, the limits. |

---

### Task 1: Sign the apps with the owner's certificate

**Files:**
- Modify: `scripts/make-app.sh:39` and `:67` (the two `codesign --force --sign -` lines)

- [ ] **Step 1: Find the identity once, near the top of the script.**

`FF_SIGN_IDENTITY` wins when it is set. Else the first identity whose name starts with `Apple Development` in the output of `security find-identity -v -p codesigning`. Else `-` (no identity, as today). The script prints one line that says which one it uses.

- [ ] **Step 2: Use it in the two `codesign` lines.** `codesign --force --sign "$IDENTITY" "$APP"`, and the same for `"$DECK"`.

- [ ] **Step 3: Check.** Do not run the whole script: it also copies `ff` to `~/.local/bin`, which is outside this repository.

Run: `bash -n scripts/make-app.sh; echo $?`
Expected: `0`.
Run the lines of Step 1 alone in a shell, with `echo "$IDENTITY"` after them.
Expected: `-` on a Mac with no certificate, and the name of the certificate on a Mac that has one. The owner runs the whole script at Gate A, line 1.

- [ ] **Step 4: Commit.** The owner makes the certificate in Xcode (Xcode > Settings > Accounts > Manage Certificates > + > Apple Development) at any time before Gate A. Do not wait for it here.

---

### Task 2: A real app in the layout, in FFCore

**Files:**
- Modify: `Sources/FFCore/Applications.swift`
- Create: `Sources/FFCore/RealApps.swift`
- Test: `Tests/FFCoreTests/ApplicationsTests.swift`, `Tests/FFCoreTests/RealAppsTests.swift` (new)

**Interfaces:**
- Produces:

```swift
public enum DeckApp: Hashable, Sendable {
    case board, terminal, web
    /// A real app, by the name that the owner wrote, such as "Safari".
    case real(String)
    /// The Deck's own apps, in the order of the Lightbox. In place of `allCases`.
    public static let own: [DeckApp] = [.board, .terminal, .web]
    /// From a word of an application file. Nil for `none` and for an empty word. In place of `init(rawValue:)`.
    public init?(word: String)
    public var isReal: Bool { get }
    /// "board", "terminal", "web", or the real app's name as written. For the messages.
    public var word: String { get }
}
// `==` and `hash(into:)` take a real app's name with no regard to letter case: `.real("Safari") == .real("safari")`.

extension ApplicationLayout {
    /// The file whose properties set the positions, as `file`. Nil when the positions are the Deck's own.
    public var setBy: String?
    public init(project: (file: String, markdown: String)?, standard: (file: String, markdown: String)?,
                isOnThisMac: (String) -> Bool = { _ in true })
}
extension Vaults {
    public func applicationLayout(for project: String,
                                  isOnThisMac: (String) -> Bool = { RealApps.url(named: $0) != nil }) -> ApplicationLayout
}

public enum RealApps {
    /// /Applications, ~/Applications, /System/Applications, /System/Applications/Utilities, /Applications/Utilities.
    public static let folders: [URL]
    /// The app with this name, as `open -a` takes it: "Safari", "safari" or "Safari.app". The first folder wins.
    public static func url(named name: String, in folders: [URL] = folders) -> URL?
    public static func bundleID(named name: String, in folders: [URL] = folders) -> String?
}
```

- The memberwise `init(apps:sections:messages:file:)` gets `setBy: String? = nil` as its last parameter.
- `ordered` uses `DeckApp.own` in place of `DeckApp.allCases`. `place(after:from:)` does not change.
- The rules of the words, in `init(project:standard:isOnThisMac:)`:
  - `board`, `terminal`, `web` and `none`, in any letter case, mean what they mean today. Every other word is `.real(word)`, with the word as written.
  - A real app for which `isOnThisMac` is false: the position is empty. Message: `"\(file).md: no app with the name “\(word)” is on this Mac, so `\(position)` is empty. The words for the Deck's own apps are board, terminal, web and none."`
  - A real app whose position has the property `"\(position) window"` with a word that is not `own` (letter case does not count): the position is empty. Message: `"\(file).md: “\(word)” is not a word for `\(position) window`. The word is own. `\(position)` is empty."` With no such property it is `own`. For a Deck app the property is not looked at.
  - The message for an app in two positions uses `app.word`.
- `RealApps.url(named:in:)`: a name with `/` in it, or an empty name, is no app. A match is a folder entry `<name>.app`, compared with no regard to letter case; `name` can have `.app` at its end already. `// ponytail: the standard folders only. An app in a different folder is not found; ask Launch Services when one is needed.`

- [ ] **Step 1: Write the failing tests.**

In `ApplicationsTests.swift` (it has `file(_:_:)` already):

```swift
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
```

The test `wordsOfAPosition` of today says that an unknown word gives a message. Change that one assertion: the unknown word is now a real app at its position, and the message list has no entry for it.

In `RealAppsTests.swift`:

```swift
@Test func realAppsAreFoundInTheAppFolders() throws {
    let root = try makeTempDir()
    let first = root.appendingPathComponent("A"), second = root.appendingPathComponent("B")
    for app in [first.appendingPathComponent("Safari.app"), second.appendingPathComponent("Safari.app"), second.appendingPathComponent("iTerm.app")] {
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    }
    let folders = [first, second, root.appendingPathComponent("not there")]
    #expect(RealApps.url(named: "safari", in: folders)?.path == first.appendingPathComponent("Safari.app").path)
    #expect(RealApps.url(named: "iTerm.app", in: folders)?.lastPathComponent == "iTerm.app")
    for bad in ["Nothing", "", "../A/Safari", "/bin/sh", "A/Safari"] { #expect(RealApps.url(named: bad, in: folders) == nil) }
    #expect(RealApps.bundleID(named: "Safari", in: folders) == nil) // A folder with no Info.plist has no bundle ID.
}
```

- [ ] **Step 2: Run them, and see them fail.** Run: `swift test > /tmp/t.log 2>&1; echo $?; tail -30 /tmp/t.log`. Expected: not 0; the errors name `real`, `setBy`, `isOnThisMac` and `RealApps`.
- [ ] **Step 3: Write the code** of the Interfaces block. Every `switch` over `DeckApp` in `FFDeck` gets a `case .real` that does nothing for now, so the package builds: `enter(_:)` and `name(of:)` in `ApplicationCard.swift`, `isThere(_:of:)` and the `ForEach` in `LightboxView.swift`.
- [ ] **Step 4: Run all tests.** Run: `swift test > /tmp/t.log 2>&1; echo $?; grep "Test run with" /tmp/t.log`. Expected: `0`, two lines with "passed".
- [ ] **Step 5: Commit.**

---

### Task 3: Where a row opens, which Shift-arrow leaves a page, and the window's frame, in FFCore

**Files:**
- Modify: `Sources/FFCore/Applications.swift`, `Sources/FFCore/RealApps.swift`
- Test: `Tests/FFCoreTests/ApplicationsTests.swift`, `Tests/FFCoreTests/RealAppsTests.swift`

**Interfaces:**
- Consumes: `DeckApp.real`, `ApplicationLayout.setBy`, `position(of:)` from Task 2.
- Produces:

```swift
/// Where an item of a project opens. See "A row goes to its app" in the design.
public enum RowTarget: Equatable, Sendable {
    /// In the project's window of this real app.
    case window(DeckApp)
    /// As a tab of the project's web card.
    case webCard
    /// The Deck hides and macOS opens it, as before.
    case outside
}

extension ApplicationLayout {
    /// `openerID`: the bundle ID of the app that opens the item, nil when no app does.
    /// `bundleID`: the bundle ID of a real app, from its name in the file.
    public func target(openerID: String?, isWebLink: Bool, bundleID: (String) -> String?) -> RowTarget
}

extension BelowMove {
    /// True when a web page that has the keys gives this Shift-arrow to the Deck, because it is a move from that place.
    public func leavesPage(below: Below?, onProjects: Bool) -> Bool
}

public enum WindowPlace {
    /// The height of the Deck's own line above the real window, in points.
    public static let header: CGFloat = 72
    /// The frame of the real window for the Accessibility API, which counts y down from the top of the first screen.
    /// `screen` is the Deck's screen as AppKit gives it (y up); `primaryHeight` is the height of the first screen.
    public static func window(onScreen screen: CGRect, primaryHeight: CGFloat) -> CGRect
}
```

- `target`: the positions in the order left, down, right. The first one that holds `.real(name)` with `bundleID(name)` equal to `openerID` (letter case does not count) gives `.window`. Else `.webCard` when `isWebLink`, `setBy != nil` and `web` has a position. Else `.outside`.
- `leavesPage`: `.up` when `below == .app(.web)`. `.down` when `below == nil` and `onProjects` is false. Every other case is false.
- `window(onScreen:primaryHeight:)`: the card is 86% of the screen's width and 80% of its height, in the middle, as in `CarouselView`. The window is the card with `header` taken from its top. Each of the four numbers is rounded with `.rounded()`.

- [ ] **Step 1: Write the failing tests.**

```swift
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
```

```swift
@Test func theFrameOfARealWindow() {
    // The laptop screen is the first screen. The card of the test of 2026-12-01 was x 105 y 98 w 1302 h 786.
    #expect(WindowPlace.window(onScreen: CGRect(x: 0, y: 0, width: 1512, height: 982), primaryHeight: 982) == CGRect(x: 106, y: 170, width: 1300, height: 714))
    // A larger screen to the left of it, with its bottom at the same height. Its card was x -2381 y -314 w 2202 h 1152.
    #expect(WindowPlace.window(onScreen: CGRect(x: -2560, y: 0, width: 2560, height: 1440), primaryHeight: 982) == CGRect(x: -2381, y: -242, width: 2202, height: 1080))
}
```

- [ ] **Step 2: Run them, and see them fail** (as Task 2, Step 2). Expected: the errors name `RowTarget`, `leavesPage` and `WindowPlace`.
- [ ] **Step 3: Write the code.**
- [ ] **Step 4: Run all tests** (as Task 2, Step 4). Expected: `0`.
- [ ] **Step 5: Commit.**

---

### Task 4: The web page gives up its Shift-arrow, and a link row goes to the web card

No Accessibility call in this task.

**Files:**
- Modify: `Sources/FFDeck/main.swift` (the `if model.pageHasKeys` block of `handle`), `Sources/FFDeck/DeckModel.swift` (`activate()`, `openLink(_:)`), `Sources/FFDeck/WebCard.swift` (`openLinks(all:)`, the hint at line 303)

**Interfaces:**
- Consumes: `target(openerID:isWebLink:bundleID:)`, `leavesPage(below:onProjects:)`, `RealApps.bundleID(named:)`.
- Produces, in `DeckModel`:

```swift
/// The bundle ID of the app that opens a row: the terminal app of the settings for a repository, Obsidian
/// ("md.obsidian") for a note, else the app that macOS opens the file or the link with.
func openerID(of resource: Resource) -> String?
/// Where a row of the middle card opens. `.outside` for a card that is no project card.
func target(of resource: Resource) -> RowTarget
/// Adds these links as tabs of the middle project's web card and shows it. The part of `openLinks(all:)` after `wanted`.
func openTabs(_ wanted: [Resource])
```

- [ ] **Step 1: The page's Shift-arrows.** In `handle`, at the top of the `if model.pageHasKeys` block, before `guard modifiers == .command`: a Shift-up or Shift-down with no other modifier, for which `leavesPage(below: model.below, onProjects: model.onProjects)` is true, is the Deck's. A repeat is dropped. Shift-up calls `model.hideLinks()`. Shift-down calls `model.leavePage()` and then `model.switchLevel()`. Every other key goes on as today.
- [ ] **Step 2: The row's target.** Write the three functions. `openLinks(all:)` calls `openTabs`. In `activate()`, after the two early returns for a task link and a `deck://card/` link, and in `openLink(_:)` after the `#id` case: `.webCard` calls `openTabs` with the one link; `.outside` and, for now, `.window` do what the code does today.
- [ ] **Step 3: The hint lines.** The spec's rule: each place names each Shift-arrow that is a move from it. The places of today were read on 2026-12-01: the top level has the tab "⇧↓ show", a project card has "⇧↑ cards" and the tab "⇧↓ applications", the application card, the board and the terminal card name theirs. One is missing: the web card of a project says only "esc applications". Make it "⇧↑ or esc applications".
- [ ] **Step 4: Build and trial run.** By "Trial run". The scratch vault has `Applications/Default.md` with `left: board`, `right: web`, `down: terminal`, and the project Alpha with one `https://example.com/` link. Log `model.target(of:)` for that row: expected `webCard`. Remove `Default.md`, call `model.reload()`, wait, log again: expected `outside`. Take a picture of the project's web card (`model.enter(.app(.web))`): its hint line has "⇧↑ or esc applications". Never call `activate()`.
- [ ] **Step 5: Run all tests, then commit.** `grep -c FF_SNAP Sources/FFDeck/main.swift` prints 0 first.

---

### Task 5: A real window at a position — the first thin part, then Gate A

The owner goes to a position that holds a real app, sees its window in the card's place, and goes back with Shift-up. Nothing more.

**Files:**
- Create: `Sources/FFDeck/RealWindows.swift`, `Sources/FFDeck/WindowCard.swift`
- Modify: `Sources/FFDeck/DeckModel.swift` (stored values), `Sources/FFDeck/ApplicationCard.swift` (`enter`, `settle`, `name(of:)`), `Sources/FFDeck/CarouselView.swift` (the view, next to `TerminalCard`), `Sources/FFDeck/main.swift`

**Interfaces:**
- Consumes: `WindowPlace.window(onScreen:primaryHeight:)`, `RealApps.url(named:)`, `RealApps.bundleID(named:)`.
- Produces:

```swift
// RealWindows.swift. The worked examples are prototype-window-identity.swift and prototype-window-fullscreen.swift.
@MainActor enum RealWindows {
    static var isTrusted: Bool { get }
    /// Asks macOS to show its question for the Accessibility permission.
    static func askForPermission()
    static func windows(of pid: pid_t) -> [AXUIElement]
    static func mainWindow(of pid: pid_t) -> AXUIElement?
    /// Presses the menu item "New Window": letter case does not count, and the item is directly in a menu of the menu bar.
    static func pressNewWindow(of pid: pid_t) -> Bool
    static func isFullScreen(_ window: AXUIElement) -> Bool
    static func unminimise(_ window: AXUIElement)
    /// Size, position, size, two times: a window that changes screens stops at a wrong place on the first pass.
    static func place(_ window: AXUIElement, at frame: CGRect)
    /// Raises the window and makes it the main window of its app.
    static func raise(_ window: AXUIElement)
    static func isThere(_ window: AXUIElement, of pid: pid_t) -> Bool
}

// DeckModel.swift, stored. Not observed.
/// The project's window of each real app: the key is the project's name and the app's name, in small letters, with "/" between.
@ObservationIgnored var heldWindows: [String: (pid: pid_t, window: AXUIElement)] = [:]
/// True puts the overlay on the level of normal windows, in front of them. False puts it on its own level, with the keys.
@ObservationIgnored var overlay: (_ behindWindow: Bool) -> Void = { _ in }
/// The frame of the Deck's screen, as AppKit gives it.
@ObservationIgnored var screenFrame: () -> CGRect = { .zero }

// WindowCard.swift, extension DeckModel.
var shownRealApp: String? { get }       // the name, when `below` is `.app(.real(name))`
var showsWindow: Bool { get }
/// Steps 1 to 6 of "When the owner goes to a window card" in the design.
func showWindow(_ app: DeckApp)
/// The overlay goes up again. `settle()` calls it when a window card shows.
func leaveWindow()

struct WindowCard: View { let card: ProjectCard; let app: String }
```

- `enter(.app(.real))` calls `showWindow`. `settle()` calls `leaveWindow()` when `showsWindow`. `ApplicationCard.name(of:)` gives a real app's name as the owner wrote it, so the line of positions says "Safari  →".
- The order inside `showWindow` matters, because the Deck hides when its panel loses the keys: (1) permission, (2) the app runs, (3) the window is there, (4) full screen and minimised, (5) the window is placed at `WindowPlace.window(onScreen: screenFrame(), primaryHeight: NSScreen.screens[0].frame.height)`, (6) `below = .app(app)`, (7) `overlay(true)`, (8) `RealWindows.raise`, (9) the app becomes the front app. Each failure before (6) leaves `below == .card` and puts the reason in `error`.
- With no permission: set `error` to `"The Deck needs the Accessibility permission to show \(name). Give it in System Settings > Privacy & Security > Accessibility, then go to \(name) again."`, call `hide()`, then `RealWindows.askForPermission()`. The overlay covers a question of macOS.
- The waits: an app that the Deck starts has 15 s to run and to have its first window; a new window has 5 s to come. The function does its waits in a `Task` with `Task.sleep`, so the Deck does not stop. A second call while one runs does nothing.
- The Deck started the app and the app then has exactly one window: the Deck takes that window. In every other case with no window held, it calls `pressNewWindow`, and the one window that was not there before is the project's window. No such item: `error` is `"\(name) has no menu item “New Window”, so the Deck cannot make a window for it. Open a row of the project card that \(name) opens: that gives it a window."`
- A full-screen window: `error` is `"The \(name) window of \(card.name) is full screen. Take it out of full screen, then go to \(name) again."`
- `main.swift`:
  - `model.overlay` sets `panel.level` to `.normal` or to the overlay's level (`NSWindow.Level.mainMenu.rawValue + 1`, now a named constant), then `orderFrontRegardless()`; for the overlay's level also `makeKey()` and `NSApp.activate()`.
  - `model.screenFrame` gives `panel.screen?.frame`.
  - `windowDidResignKey` hides only when `!waitsForPasswords && !model.showsWindow`.
  - The hot key handler reads the hot key's ID from the event (`GetEventParameter` with `kEventParamDirectObject`, `typeEventHotKeyID`). ID 1 is Control-Option-Space, as today. ID 2 is Shift-up (`kVK_UpArrow`, `shiftKey`): it calls `model.move(below: .up)`.
  - ID 2 is registered only while `model.showsWindow` and the front app is the app of the shown window. One function sets this right; call it after `showWindow` ends, in `leaveWindow`, in `hide()`, and when `NSWorkspace.didActivateApplicationNotification` comes.
- The view: the project's picture, the project's name and the app's name in the top `WindowPlace.header` points, and the line `"⇧↑ applications     ⌃⌥Space hide"` there too. Below it, where the real window sits, one line: `"The \(app) window of \(card.name) shows here."` In `CarouselView` it has the frame and the side of the other app cards.

- [ ] **Step 1: Write the code.**
- [ ] **Step 2: Build, run all tests.** `swift build > /tmp/b.log 2>&1; echo $?` prints 0 with no warning in the two new files.
- [ ] **Step 3: Trial run, with no real window.** By "Trial run", rule 6. The scratch `Default.md` has `right: Safari`. Do not send a key and do not call `enter`, `move` or `showWindow`. Set `model.below = .app(.real("Safari"))` directly and take a picture: the window card shows the project's name, "Safari" and the line of moves. Set `model.below = .card` and take a picture: the line of positions says "Safari  →". Then, with the scratch `Default.md` of Task 4, send the keys of the last plan's table (project card, Shift-down, Left, Shift-up, Shift-down, Shift-up, Shift-up): the log lines are as they were.
- [ ] **Step 4: Commit.**
- [ ] **Step 5: Gate A. Stop here.** Give the owner this list, and wait for the report.

**Gate A, for the owner, by hand:**

1. Make the certificate in Xcode, if it is not there yet. Run `scripts/make-app.sh --install`. It must say that it signs with "Apple Development".
2. In your vault, write `Applications/<one project>.md` with `left: board`, `right: Safari`, `down: terminal`.
3. Open the Deck. Go to that project. Shift-down, then Right. The Deck hides and macOS asks for the permission. Give it. Open the Deck again, and go Right again.
4. You see one new Safari window in the card's place. The Deck is round it, with the project's name and "⇧↑ applications". The menu bar shows Safari's menus. Typing goes to Safari.
5. Press Shift-up. The application card shows, and the Deck has the keys. Go Right again: the same Safari window shows. No second window.
6. Hold Shift-up for two seconds in the Safari window. You are on the application card, not on the project card.
7. Go to a different app with Command-Tab while the Safari window shows, and press Shift-up there. That app gets the key; the Deck does not move.
8. Run `scripts/make-app.sh --install` again. Open the Deck and go Right. macOS does not ask for the permission again.

---

### Task 6: While a window card shows

**Files:**
- Modify: `Sources/FFDeck/WindowCard.swift`, `Sources/FFDeck/RealWindows.swift`, `Sources/FFDeck/main.swift`, `Sources/FFDeck/DeckModel.swift` (`reload()`)

**Interfaces:**
- Consumes: Task 5.
- Produces:

```swift
// RealWindows.swift
/// Calls `gone` one time when the window closes. The worked example is step 5 of prototype-window-fullscreen.swift.
static func watch(_ window: AXUIElement, of pid: pid_t, gone: @escaping @MainActor () -> Void)
/// The window's number in the window server's list: the front-most window of this app with the same frame.
static func number(of window: AXUIElement, pid: pid_t) -> CGWindowID?

// WindowCard.swift, extension DeckModel
/// The window of this key is gone, or its app quit. The Deck forgets it; if it shows, the application card shows.
func windowGone(_ key: String)
/// Shows the window card that `below` names again: after a click on the background, after the Deck was hidden.
func showWindowAgain()
```

- **The window is gone** (`watch`, and `NSWorkspace.didTerminateApplicationNotification` for the app): `windowGone` takes the entry out of `heldWindows`. If that window shows: `below = .card`; and `overlay(false)` only when the front app is the Deck or was the app of the window. If a third app is in front, the overlay stays where it is, and it goes up when the owner next comes to the Deck: `show()`, `applicationDidBecomeActive` and `windowDidBecomeKey` call `overlay(false)` when `!model.showsWindow` and the panel is on the level of normal windows.
- **The Deck gets the keys or becomes the active app while a window card shows** (a click on the background, Command-Tab, the Dock, the app opened again): `showWindowAgain()`. It is the answer that the test proved: `NSApp.activate(ignoringOtherApps: true)`, then 0.3 s later `overlay(true)`, `RealWindows.raise`, and the app becomes the front app. If the window is not there now, it calls `windowGone`. A flag stops a second call during those 0.3 s.
- **Control-Option-Space** hides as today; `below` stays. `show()` then calls `showWindowAgain()` in place of `makeKey()` when `model.showsWindow`.
- **The app of the card is the front app again** (`didActivateApplicationNotification`) and `RealWindows.mainWindow` is the project's window: `panel.order(.below, relativeTo:)` with `RealWindows.number(of:pid:)`. With no number, nothing.
- **`reload()`**: an entry of `heldWindows` whose project has that app at no position now is taken out. The window stays open.

- [ ] **Step 1: Write the code.**
- [ ] **Step 2: Build, run all tests, and the trial run of Task 5, Step 3 again.** The log lines and the pictures are as they were.
- [ ] **Step 3: Commit.**

---

### Task 7: A row goes to its window

**Files:**
- Modify: `Sources/FFDeck/WindowCard.swift`, `Sources/FFDeck/DeckModel.swift` (`activate()`, `openLink(_:)`)

**Interfaces:**
- Consumes: `target(of:)` from Task 4, `showWindow` from Task 5.
- Produces: `func showWindow(_ app: DeckApp, opening item: String? = nil, else outside: @escaping () -> Void = {})`, in place of `showWindow(_:)`.

- `.window(app)` in `activate()` and `openLink(_:)` calls `showWindow(app, opening: item, else: { what the code did before })`. `item` is what `open` gets today: the path of a repository or a file, the `obsidian://` address of a note, the address of a link.
- With an item, after the steps "permission" and "the app runs": the project's window becomes the app's main window (`RealWindows.raise`), and the Deck makes that window first when it holds none and the app has the menu item. Then `Launcher.open("-g", "-b", bundleID, item)`. Then the Deck waits until the app has a main window (3 s for an app that ran, 15 s for one that it started), and **that main window is the project's window from now on**. Then steps (5) to (9) of Task 5.
- **Every failure with an item** (no permission, the app does not start, no main window in time, a full-screen window, `open` fails): `error` gets the reason, and `outside()` runs. The owner asked for the item, so the item opens as before and the Deck hides. With no permission the Deck does not ask macOS here: only the arrow to the position asks.

- [ ] **Step 1: Write the code.**
- [ ] **Step 2: Build, run all tests.** Trial run: with `right: Safari` in the scratch `Default.md`, log `model.target(of:)` for the `https://example.com/` row. Expected: `window(real("Safari"))` when Safari is the default browser of this Mac. Never call `activate()`.
- [ ] **Step 3: Commit.**

---

### Task 8: The Lightbox, the README, then Gate B

**Files:**
- Modify: `Sources/FFDeck/LightboxView.swift`, `Sources/FFDeck/ApplicationCard.swift`, `README.md` (after "The application card")

- [ ] **Step 1: The Lightbox.** `isThere(.real(name), of: card)` is true when `heldWindows` has that window and `RealWindows.isThere` says yes. A real app has a tile in the style of `terminalTile`, with the app's name and the symbol `macwindow`.
- [ ] **Step 2: The README.** A part "A real app at a position", in the README's style. It says: the two new lines of the file with one example; `Terminal.app` for Apple's Terminal; the Accessibility permission and where to give it; the certificate and why; that Shift-up goes back and that the app does not get that key; that a row opens in the project's window; that a link opens in the web card only when a file sets the positions; that a web page now gives up Shift-up. And the limits: Safari and iTerm are tested; an app needs the menu item "New Window" directly in a menu, in English; Xcode and Apple's Terminal do not work yet; a full-screen window is not moved; windows on a different desktop are not checked; the Deck forgets its windows when it starts again.
- [ ] **Step 3: Build, run all tests, trial run.** A picture of the Lightbox with the scratch `Default.md` of Task 5: no tile for Safari, because the Deck holds no window in a trial run. `grep -c FF_SNAP Sources/FFDeck/main.swift` prints 0.
- [ ] **Step 4: Commit.**
- [ ] **Step 5: Gate B. Stop here.** Give the owner this list, and wait for the report.

**Gate B, for the owner, by hand, after `scripts/make-app.sh --install`:**

1. Gate A, lines 4 to 7, again.
2. With the Safari window showing, click the Deck's background. The Safari window is in front again and typing goes to Safari.
3. With the Safari window showing, press Control-Option-Space. The Deck hides and the Safari window stays. Press it again: the Deck is back with the Safari window in front.
4. With the Safari window showing, go to a different app with Command-Tab, then back to Safari with Command-Tab. The Safari window is in front of the Deck, and the Deck covers all other windows.
5. On the project card, press Return on a link. The link opens in the project's Safari window, and that window shows in the card's place.
6. With the Safari window showing, close it with Command-W. The application card shows, and the arrow keys work.
7. Go Right again (a new window comes), then quit Safari with Command-Q. The application card shows, and the arrow keys work.
8. Open the Lightbox with key L: the project has a "Safari" tile while its window is open.
9. With the Safari window showing, change `right: Safari` to `right: web` in the file and save. The window stays. Shift-up goes to the application card, and Right now shows the web card.
10. Give a second project the same file. Go to Safari in both projects. Each project shows its own window; the Deck does not move the window of the other project.
11. In a web page of the web card, with the cursor in the page, press Shift-up. The application card shows.
12. Put `down: iTerm` in the file and go Down: one new iTerm window shows in the card's place.
13. Look at the second screen: open the Deck with the pointer on it, and go to the Safari window. It is in the card's place on that screen.

---

## Trial run

Rules 1 to 5 are the part "Trial run" of `docs/superpowers/plans/2026-12-01-application-card.md`: scratch vaults with the names `Scratch Human` and `Scratch Claude`; temporary `FF_SNAP` code in `main.swift` before `show()`; the three guards (the build's own exit status, `FF_SNAP` in the binary, a time limit); nothing that runs `open`; `main.swift` copied back, with `grep -c FF_SNAP` at 0, before a commit. Two more rules for this plan:

6. **No real window.** A debug binary that the terminal starts has the terminal's Accessibility permission, so its Accessibility calls work on the owner's real apps. A trial run never goes to a position that holds a real app: no arrow key to it, no `enter`, `move`, `showWindow` or `showWindowAgain`. A scratch file may name a real app only for a step that sets `model.below` directly for a picture, or that logs `model.target(of:)`.
7. **No `activate()` and no `openLink`.** A row's target is checked through `model.target(of:)` and by reading the code.
