# The window card, stage 1 — Design

Date: 2026-12-01
Status: approved by the owner on 2026-12-01

## Why

The Deck cannot hold a full app in a card. The terminal card is a library and the web card is a small browser. The
owner wants to use real apps for a project: Safari with its logins, iTerm, an editor.

The application card gave each project three positions, and a file that says which app is in each position. Until
now a position can hold only the board, the terminal card or the web card. This design lets a position hold a
**real app**: an app on the Mac that is not a part of the Deck.

macOS does not let one app draw the window of a different app inside itself. So the Deck does the next best thing:
it puts the real app's window in the card's place, and it is the background behind that window. Five tests on the
branch `prototype/window-card` showed that each part of this works. See "What the tests showed".

## The stages

The work has three stages. This design is stage 1 only.

1. **A real app at a position, with its own window.** This design.
2. **Shared windows.** An app that has one window for all projects, such as Slack, with a link that the app opens
   for each project.
3. **The windows of other projects are hidden** when the owner goes to a project.

## What the owner gets

```
---
left: board
right: Safari
right window: own
down: terminal
---
```

With this file, Right from the project's application card shows the project's own Safari window, in the card's
place, with the Deck round it. The Deck made that window for this project. Shift-up goes back to the application
card. Return on a link of the project card opens the link in that Safari window, and shows it.

## Words

- **Real app**: an app on the Mac that is not a part of the Deck.
- **Window card**: what the Deck shows at a position that holds a real app. It is the Deck's own drawing, with the
  real app's window in front of it.
- **The project's window**: the one window of that app that the Deck holds for this project and this position.
- **Deck app**: the board, the terminal card or the web card.

## The owner's rules

The owner gave these rules. Each part of the design follows them.

1. The owner is responsible for what they open. The Deck never closes a window, never hides a window, and never
   follows what the owner does in a window.
2. When the owner goes from one project to a different one, the windows of the first project stay where they are.
   (Stage 3 looks at this again.)
3. The file says how a real app gets its window. This is decided when the owner writes the file, not by a guess of
   the Deck at run time.
4. An item of a project opens in the project's position for the app that opens it, if and only if the project has
   such a position. Only if it has none, the Deck hides and the outside app opens the item, as today.
5. The Deck does not hide when a real app shows at a position. The Deck is the background.
6. The Shift-arrows always move in the Deck, from every place, also when a real app has the keys.
7. The Deck always shows which moves are possible from the place where the owner is.

## Goals

- A position can hold a real app, by its name, in the application file.
- The Deck makes one window of that app for the project, puts it in the card's place, and gives it the keys.
- The Deck is the background of that window, and it shows the moves that are possible.
- Shift-up goes back to the application card from a real app.
- Return on a row opens the item by rule 4.
- Shift-up also goes back from a web page that has the keys. One rule for all apps.
- Each place of the Deck shows each Shift-arrow that is a move from it.

## Non-goals

- Shared windows, and the word `shared`. Stage 2.
- A link or a file that a position opens by itself when it shows (`right opens:`). Stage 2.
- Hiding the windows of other projects. Stage 3.
- A rule that says which app opens a type of file ("open with"). The macOS default decides.
- A window that the Deck finds again after the Deck starts again. See "What the Deck does with a window".
- An app whose menu item for a new window has a name that is not "New Window".
- A window that is full screen. The Deck says that it cannot move it.
- A window on a different desktop (a macOS Space). The Deck does not look for this, because no public function
  says on which desktop a window is. The Deck's overlay is on all desktops, so macOS can change the desktop and the
  window card can still be right. The README says that this is not checked.
- An app that must work on the first day, other than Safari and iTerm. Those two are tested. A different app works
  when it has a menu item "New Window" directly in a menu of its menu bar. Xcode has it one level down, and in
  Apple's Terminal it is a menu of its own: these two do not work in stage 1.
- More than three positions. Two windows of one app for one project. A size setting for a window.
- A repository row that opens in the Deck's terminal card.
- A window card for a card that is not a project card.
- iOS.

## Anti-goals

These make the work a failure, also when all the rest is good:

- The Deck closes or hides a window. Or it moves a window that is not the project's window of the position that
  shows.
- A place with no way back. When a real app has the keys, Shift-up must go back. When the project's window is gone,
  the Deck must show the application card by itself.
- An AI session decides which app starts. The name of a real app comes from the owner's vault only.
- The Deck takes Shift-up from an app while no window card shows, or while a different app is the front app.
- Two things have the keys at one time, or the Deck's state says "window card" while the Deck's overlay covers the
  real window.
- A test or a trial run shows the Deck's overlay on the owner's screen, or closes or moves a window of the owner's
  that the test did not make.

## The file

The application file is as it is today, with two additions.

- `left`, `right` and `down` each take one word today: `board`, `terminal`, `web` or `none`. Now a value that is
  none of these is **the name of a real app**, such as `Safari`, `iTerm` or `Visual Studio Code`. Letter case does
  not count. The Deck finds the app as `open -a <name>` finds it.
- `<position> window:` says how the app gets its window, such as `right window: own`. Stage 1 knows one word:
  `own`. When the line is not there, it is `own`. (The builder's call.)
- No app with that name on this Mac: the position is empty, and the card says which name, in which file. The vault
  is on more than one Mac, so an app can be on one Mac and not on a different one.
- A word for `<position> window` that is not `own`: the position is empty, and the card says which word.
- `<position> window` has no meaning for a Deck app.
- The words of today win. `terminal`, in any letter case, is the Deck's terminal card. Apple's Terminal app is
  written `Terminal.app`. The README says so.
- All rules of today stay: the positions come from one file as a set; an app can be in one position only, and the
  first one counts; the Deck reads `Applications/` of the owner's vault only; the Deck does not write these files.

## The window card

The Deck draws the window card as it draws the other app cards: the project's picture behind, the project's name,
the name of the app, and the line of moves. The real app's window covers the place where a Deck app shows its
content. The window keeps its own title bar: the Deck cannot take it away.

- The line of moves says "⇧↑ applications". It is always in view while the real window shows.
- The menu bar of macOS shows above the Deck while a window card shows, with the menus of the real app. The owner
  needs those menus.
- The application card's line of positions shows the app's name: "← Board   ↓ Terminal   Safari →".
- In the Lightbox, a real app shows below its project when the Deck holds its window, by the rule of today: an app
  shows only when it is there.

## Where the owner can go

| From | Key | To |
|---|---|---|
| Application card | The arrow of a position that holds a real app | The window card |
| Window card (the real app has the keys) | Shift-up | The application card |
| Window card | Control-Option-Space | The Deck hides, as always. The window stays on the screen. |
| A web page that has the keys | A Shift-arrow that is a move from that place | That move |

- From a window card, Shift-up is the only move. All other keys go to the real app, Esc too.
- **The cost, which the owner accepted:** while a window card shows and its app is the front app, that app does not
  get Shift-up. The Deck takes the key before the app sees it. Shift-down, Option-Shift-up and Command-Shift-up
  still go to the app.
- The Deck takes Shift-up from other apps only while a window card shows **and** the app of that card is the front
  app. In all other cases the key belongs to the app that has it. The rule names the app, not the window: when the
  owner is in a different window of that same app, Shift-up still goes back to the application card.
- **The web card changes.** Today a web page that has the keys keeps the Shift-arrows, and the owner presses
  Command-Esc first. Now the page gives up each Shift-arrow that is a move from that place. On a project's web card
  that is Shift-up only: it goes to the application card. On a web card of the top level that is Shift-down only:
  it goes to the level of the projects, as it does today when the Deck has the keys. A Shift-arrow that is no move
  stays with the page. The owner chose this: one rule for all apps.
- The board and the terminal card keep their keys.
- **Each place shows its moves.** The places are: a card of the top level, a project card, an application card, the
  board, the terminal card, the web card and the window card. Each one has a line or a tab that names each
  Shift-arrow that is a move from it. Stage 1 looks at each place and adds what is not there.

## What the Deck does with a window

**When the owner goes to a window card:**

1. The Deck needs the Accessibility permission of macOS. Without it, the Deck asks macOS to show its question, the
   owner stays on the application card, and the card says where to give the permission. The Deck's overlay covers
   a question of macOS, so the overlay goes down or hides before the Deck asks.
2. An app that does not run is started, in the background. If it does not start in time, the owner stays on the
   application card, and the card says so.
3. The Deck uses the project's window, if it holds one and the window is still there. If not, it makes one: it
   presses the app's menu item with the name "New Window" (letter case does not count; the item is directly in a
   menu of the menu bar), and the new window is the project's window. Exception: when the Deck started the app in step 2 and the app then has exactly one window, the
   Deck takes that window and makes no second one. (The builder's call.)
4. An app with no menu item "New Window": the owner stays on the application card, and the card says that the Deck
   cannot make a window for this app, and that a row of the project card can give it one. See "A row goes to its
   app".
5. A project's window that is full screen: the owner stays on the application card, and the card says that the
   owner must take the window out of full screen. A window that is minimised comes back.
6. The Deck's overlay goes down to the level of normal windows and comes to the front. Then the project's window
   is put in the card's place, on the screen where the Deck is, and comes in front of the Deck. The app becomes the
   front app. The order from front to back is: the project's window, the Deck, all other windows.

**When the owner goes back (Shift-up):** the Deck's overlay goes up to its own level again, the Deck has the keys,
and the application card shows. The project's window stays where it is, open, behind the overlay. The Deck does not
close it, hide it or move it.

**While a window card shows:**

- The owner closes the project's window, or the app quits: the Deck shows the application card by itself, and it
  has the keys. The next visit makes a new window.
- The owner brings a different app to the front: its window is in front of the Deck. The Deck does nothing. The
  Deck does not take Shift-up now. When the app of the card is the front app again and the project's window is its
  main window, the order is again: the project's window, the Deck, all other windows.
- The owner clicks the Deck's background: the project's window comes to the front again and gets the keys. A
  click brings the Deck's overlay in front of the window. The test showed the answer that works: the Deck becomes
  the active app, then it shows the window card as it does from the application card. A raise of the window alone
  brings the window to the front, but it leaves the keys with the Deck.
- The Deck becomes the active app in a different way (Command-Tab to the Deck, a click on its Dock icon, or the
  owner opens the app again): the same as a click on the background. The Deck's overlay must never cover the
  project's window while the window card shows.
- The project's window goes while a third app is the front app: the Deck's state changes to the application card,
  but the Deck does not come in front of the app that the owner uses. Its overlay goes up and takes the keys when
  the owner next comes to the Deck.
- Control-Option-Space hides the Deck. The project's window stays on the screen. Control-Option-Space again shows
  the Deck at the same window card, with the window in front, as the terminal card comes back today. If the window
  is gone, the application card shows.

**Which window is the project's window:**

- The Deck holds it in memory, for a project and a position. It does not write it to a file.
- So after the Deck starts again, or after the app starts again, the Deck holds no window. The next visit makes a
  new one. The old one is the owner's, and the owner closes it. The owner accepted this.
- When the file gives the position a different app, the Deck forgets the window. The window stays open.
- macOS gives a window no lasting name. The tests showed that the Deck can find a window again after a restart of
  the Deck, by the window's number, while the app runs. Stage 1 does not use this. It is there for a later stage.

## A row goes to its app

This is the owner's rule 4. It holds for Return on a row, for a click on a row, and for a link in a card's text. It
holds on a project card and on an application card. Key E and the gear button stay as they are.

The Deck decides in this order:

1. It finds the app that opens the item. For a file or a link, this is the app that macOS opens it with. For a
   repository row, it is the terminal app of the settings, as today. For a note row, it is Obsidian, as today.
2. **That app is a real app at a position of this project:** the Deck goes to that window card. It makes the
   project's window the main window of the app first, and it makes that window if it holds none. Then it opens the
   item in the app. The tests showed that the app then puts the item in that window. After the item is open, the
   project's window is the main window of the app: if the app made a new window for the item, as an app for
   documents does, that new window is now the project's window, and the old one stays where it is.
   An app with no menu item "New Window" gets its window in this way: the Deck opens the item, then takes the app's
   main window.
3. **The item is an https link, and a file gives this project a position with `web`:** the link opens as a tab of
   the project's web card, as key W does today, and the web card shows.
4. **In all other cases:** the Deck hides and the outside app opens the item, as today.

- **The window card cannot show** (no permission, the app does not start, the project's window is full screen): the
  item opens as it does today, and the Deck hides. The owner asked for the item, so the owner gets it. The message
  that says why shows the next time the Deck shows. (The builder's call. The permission goes away with each new
  build, so the other reading stops every link of such a project until the owner gives the permission again.)
- A real app at one position and `web` at a different one: step 2 comes first, so the real app gets the link.
- Rule 3 holds only when a file sets the positions: the project's file or `Applications/Default.md`. A project with
  no file and no default file has the Deck's own layout, and its links open in the outside browser, as today. The
  owner said "if and only if that application card is configured", and the builder reads "configured" as "a file
  sets it". (The builder's call. The other reading changes where every link of every project opens.)
- A card that is not a project card has no positions. Its rows open as today.
- A row can come from the AI's note. That is as today: the owner chooses the row, one row at a time, and the app
  that opens it is the same app as today. The AI's note cannot choose the app or the position.

## The permission

The Deck needs the Accessibility permission to move the window of a different app and to press its menu item. It
asks only when the owner first goes to a window card.

**The signature.** `scripts/make-app.sh` signs the app with no identity (`codesign --sign -`), and this Mac has no
signing identity today. macOS ties the permission to the exact build of such an app. So the owner would give the
permission again after each `scripts/make-app.sh --install`: take the Deck out of the list in System Settings >
Privacy & Security > Accessibility, then put it in again. This is known from how macOS works; it is not tested
here.

The owner has an Apple Developer account, and Xcode is on this Mac. So the first task of stage 1 is the signature:

- The owner makes an "Apple Development" certificate in Xcode: Xcode > Settings > Accounts > Manage Certificates.
  Only the owner can do this, because it needs the owner's Apple login.
- `scripts/make-app.sh` signs the two apps with that identity when the Mac has one, and with no identity when it
  has none. A Mac with no certificate still builds the app.
- The plan checks that the permission stays after a new build with the certificate.

## What the tests showed

Five throwaway scripts are on the local branch `prototype/window-card`, in `scripts/`. Each commit message has the
result. On this Mac, on 2026-12-01:

| Script | Result |
|---|---|
| `prototype-window-card.swift` | The Accessibility API puts a Safari window and an iTerm window in an exact place. The order is: size, position, size. A window that changes screens needs a second pass. |
| `prototype-window-identity.swift` | The menu item "New Window", pressed through the Accessibility API, makes one new window in Safari and in iTerm in 0.4 s. A link that is opened in the background goes into that new window, because it is the app's main window. The window is found again after its title changes. A TextEdit window says which file it shows. |
| `prototype-window-backdrop.swift` | A panel on the level of normal windows comes to the front; then the real window is raised and its app becomes the front app. The order is: the real window, the panel, all other windows. The owner's other Safari window stays behind the panel. |
| `prototype-shift-up-hotkey.swift` | `RegisterEventHotKey` takes Shift-up with no new permission, and it gets the key while a different app is the front app. |
| `prototype-window-fullscreen.swift` | A panel as large as the screen, made as the Deck makes its overlay, on the laptop screen and on a second screen. It goes from the overlay's level down to the level of normal windows and up again. On the lower level the real window is directly in front of it, in the exact place, and the menu bar is above it. Shift-up goes back. An `AXObserver` tells the panel in 0.1 s that the window closed. A click on the panel: see "While a window card shows". The owner saw the menu bar while the real window showed. The owner's Dock hides by itself, so it was not in view; a Dock that always shows is not tested. |

## Not proved: check these first

These things are not proved, and the plan checks them before it builds on them:

1. The Accessibility permission of the Deck's app stays after a new build, when the app has the certificate.
2. The Deck's own process does what the test process did. The test was a small process with no Dock icon. The Deck
   is a normal app with a Dock icon.
3. A Mac that is not in English: the menu item has a different name there. Stage 1 says so in the README.

## Approaches

Three ways to show a real app were looked at.

1. **The Deck is the background, and the Accessibility API puts the real window in front of it.** **Chosen.** It
   follows the owner's rules 5, 6 and 7. It needs one permission. Each part is tested.
2. **The Deck hides, and the real window is on the desktop.** This is what a row does today. It is the smallest
   change. But the owner's other windows show too, the Deck cannot show the moves, and it does not feel like a
   card. The owner's rule 5 says no.
3. **The Deck shows a live picture of the real window inside a card, and sends the keys and the clicks on.** It
   needs the Screen Recording permission too, the picture is late, and sending keys and clicks to a different app
   breaks in many small ways.

Two ways to get a window were looked at. **The menu item "New Window", pressed through the Accessibility API**, is
chosen: it is tested, it is the same for each app that has the item, and it needs no new permission. A small
AppleScript for each app gives more control, but each app needs its own script, and macOS asks for one more
permission for each app.

Two ways to get Shift-up from a different app were looked at. **A hot key** (`RegisterEventHotKey`) is chosen: the
Deck has one today, and it is tested. An event tap sees all keys of all apps, which is more than the Deck needs.

## Constraints

- No new outside dependency.
- Only public functions of macOS. One test used a function that is not public (`_AXUIElementGetWindow`); stage 1
  does not need it.
- The owner's vault, `FF Human`, is the owner's. No test and no development run writes to it. Tests and trial runs
  use scratch vaults with names that no real vault has, through `FF_HUMAN_VAULT` and `FF_CLAUDE_VAULT`.
- A trial run of the Deck never shows its overlay on the owner's screen, and never presses a key or a button that
  opens a thing outside the Deck.
- What needs the real screen and real apps is checked in one of two ways. (a) A throwaway script that shows a plain
  panel for some seconds. The panel can be as large as the screen. It is not the Deck, and it shows no data of the
  owner's. The script makes its own windows and closes only those, it stops by itself, and the owner says yes
  before each run. (The owner's decision of 2026-12-01.) (b) The owner, by hand, from a list in the plan, with the
  built app.
- The logic that needs no screen gets unit tests in `FFCore`: the reading of the file, the choice of where a row
  opens, and the moves.

## Left to the builder

- The names and shapes in the code. `DeckApp` is a closed list of three today; a real app needs a new shape.
- The exact look of the window card, in the style of the cards that are there.
- The exact words of the messages.
- The time limits for an app that starts and for a window that comes.
- How the Deck notices that a window is gone, and that a different app is the front app.
- How the Deck finds an app by its name.
- Which tests to write.

## What comes after

- Stage 2: shared windows, the word `shared`, and `<position> opens:`.
- Stage 3: the windows of other projects.
- The window's number in a file, so that the Deck finds a project's window again after the Deck starts again.
