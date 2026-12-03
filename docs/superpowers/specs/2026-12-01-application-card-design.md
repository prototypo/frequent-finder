# The application card — Design

Date: 2026-12-01
Status: approved by the owner on 2026-12-01; built on the branch `application-card`

## Why

The Deck cannot hold a full app in a card. Each card needs its own copy of an app: the terminal card is a library, the
web card is a small browser. The owner wants to use real apps for a project. A test on the branch
`prototype/window-card` showed that the Deck can open real apps and put their windows in position with the macOS
Accessibility API.

Before that step, the Deck needs a place for a project's apps. Today that place is fixed in the code: Shift-down
from a project card shows the Kanban board, and Shift-down again shows the terminal. A new kind of app has no place
to go.

This design makes that place. It is infrastructure. It adds no new kind of app.

## What the owner gets

Each project card gets an **application card** one step below it. The application card has three positions: left,
right and down. Each position holds one **app**. A Markdown file in the owner's vault says which app is in which
position.

```
                [ Project card ]                        level 2
                       |
[ left app ] -- [ application card ] -- [ right app ]   level 3
                       |
                 [ down app ]
```

The apps in this step are the three that the Deck has now: `board` (the project's Kanban board), `terminal` (the
project's terminal) and `web` (the web card of the project's links).

## Goals

- Shift-down from a project card shows the project's application card.
- From the application card, the owner goes left, right or down to an app, and Shift-up goes back.
- A Markdown file in the owner's vault says which app is in each position, and gives the card its text.
- One default file sets all projects that have no file of their own.
- A project with no file, in a vault with no default file, works: the Deck has a layout of its own.
- The board, the terminal and the web card work as they do today when they show. Only the way to them changes.

## Non-goals

- The window card (real apps, the Accessibility API). It is the next step, with its own design.
- New words for a position. This step has `board`, `terminal`, `web` and `none`.
- Settings for an app in the file, such as a start command or a list of links.
- The removal of the terminal card or the web card.
- An application card for a card that is not a project card.
- A change to the Big Board, the search, the themes, or the top level.
- iOS.

## Anti-goals

These make the work a failure, also when all the rest is good:

- An AI session can change which app is in a position, or the card's text. The Deck reads these files from the
  owner's vault only.
- A move between the cards ends a shell, or takes away a loaded web page or a login.
- A key that the board, the terminal or a web page uses today gets a new meaning inside that app. (Shift-down on the
  board stops; it gets no new meaning. See "Where the owner can go".)
- A place with no way back, or a state where two apps show at one time.

## The file

A project's file is `Applications/<Project name>.md` in the owner's vault. The name is matched as the project notes
are matched today: the same file-name rule, and letter case does not count.

```
---
left: board
right: web
down: terminal
---
Any text. The application card shows it.
```

- `left`, `right` and `down` each take one word: `board`, `terminal`, `web` or `none`. Letter case does not count.
- `none` makes a position empty.
- `Applications/Default.md` is the default file. It has the same format.
- The three positions come from one file, as a set. They are never mixed from two files. The Deck uses the first of
  these that has one or more of the three properties: the project's file, then the default file. With none, it uses
  its own layout: `left: board`, `right: web`, `down: terminal`. (The builder's call.)
- In the file that sets the positions, a property that is not there makes its position empty, as `none` does.
- A file with none of the three properties gives only its text. Thus a project can have its own text and the
  default positions.
- The card's text is the text of the project's file. A project with no file shows the text of the default file. With
  no default file, the card has no text.
- The text is read as a project note is read today: headings make groups, and a list item with one link is a row
  that Return opens.
- A word that the Deck does not know makes the position empty. The card says which word, in which file.
- An app can be in one position only. When a file puts it in two, the first one counts, in the order left, down,
  right. The other position is empty, and the card says so. Because the positions come from one file, this can occur
  only inside one file. When that file is the default file, each project that uses its positions shows the message.
- The Deck never reads `Applications/` of the AI's vault.
- A project with the name "Default" has the default file as its own file. This is accepted.

When the app or `ff` gives a project a new name, the project's application file gets the new name too, as the AI's
note does today. When a project is removed, its application file stays.

The Deck does not write these files, and it does not make the `Applications` folder. The owner writes them. The
README says how.

## The application card

It looks like a project card, with the project's picture and name. Its corner says "Applications". Below the text, a
line shows the three positions with the names of their apps:

```
┌──────────────────────────────────────────┐
│ FREQUENT FINDER               APPLICATIONS │
│                                          │
│ (the text of the file)                   │
│                                          │
│ ← Board        ↓ Terminal        Web →   │
└──────────────────────────────────────────┘
```

- An empty position shows nothing in that place of the line.
- A project with no board shows the board's position as "Board: none yet".

The tab below a project card says today that the board is under the card. It must say what is true: the application
card is under the card. When the project has a board, the tab keeps the board's numbers, because the owner reads
them at a glance.

## Where the owner can go

| From | Key | To |
|---|---|---|
| Project card | Shift-down | The application card |
| Application card | Shift-left, Shift-right, Shift-down | The app in that position |
| Application card | Left, Right (no Shift) | The same as with Shift |
| Application card | Up, Down (no Shift) | The row above or below in the card's text |
| Application card | Return | Opens the chosen row |
| Application card | Shift-up | The project card |
| Application card | Esc | Hides the Deck, as on a card |
| An app | Shift-up | The application card |
| An app | Esc, where Esc goes one step back today | The application card |

- A key for an empty position does nothing.
- A sideways swipe does nothing on the application card, as on the board today.
- On the application card, keys E, T and L do what they do on a project card. E opens the project's application file
  in Obsidian when the project has one, else the default file, else it says that there is no file.
- All keys inside the board, the terminal and a web page stay as they are, with one exception: Shift-down on the
  board no longer goes to the terminal. It does nothing. An app connects only to the application card, so the way to
  an app and the way back are the same. (The builder's call.)
- The terminal still gives up only Shift-up. A web page that has the keys still gives up only the keys with Command.
- The key hints on the board, the terminal and the web card say what is true after this change. The terminal's hint
  says today that Shift-up goes to the board.

What each app does when the owner goes to its position:

- **board**: shows the project's board. A project with no board gets the "new board" panel, as Shift-down on its
  project card does today. When the panel closes with no board made, the owner is on the application card.
- **terminal**: shows the project's terminal. The first time, it starts a shell in the project's folder, as today.
  The terminal no longer needs a board: a project with no board can have a terminal. A project with no folder gets
  today's message, and the owner stays on the application card.
- **web**: shows the web card of the project's links. With no tab open, it opens all the https links of the
  project's note as tabs, 9 at most, as Shift-W does today. Only the tab that shows loads its page, as today. A
  project with no https link gets today's message, and the owner stays on the application card.

Other ways to an app stay: key W on a project card, a task row of a prompt card, a hit of the search, the way back
from the Big Board, and the Lightbox. Each shows the app at once. Shift-up from the app then goes to the application
card.

A position decides which arrow goes to an app. An app with no position can still show when one of those other ways
opens it. Shift-up from it goes to the application card.

Each app comes onto the screen from its side: the left app from the left, the right app from the right, the down app
from below. The application card comes from below the project card.

## The Lightbox

For a project, the Lightbox shows from the top down: the project card, the application card, then the apps in the
order left, down, right. An app shows only when it is there: the board when the project has one, the terminal when a
shell runs, the web card when it has a tab.

## Approaches

Three ways to build it were looked at.

1. **One value for the place below a project card.** The model holds one value: nothing, the application card, or
   one app. The questions "does the board show", "does the terminal show" and "does the link card show" are answered
   from that value. The three apps keep their code and their views. **Chosen**, by the builder of this design: only
   one thing can show, so the wrong mixes cannot be written.
2. **One more on/off value for the application card**, next to the three that are there (`showsBoard`,
   `showsTerminal`, `showsLinks`). The first change is the smallest. But four on/off values have sixteen mixes and
   five are right. And the terminal depends on the board today: it shows only while `showsBoard` is true, and its
   view is built only when the project has a board. That knot must be cut in any case.
3. **The application card and the apps as cards in the ring.** The ring goes left and right only, and each card has
   one place in it. A cross under each project card does not fit, and the Lightbox and all the place counts change.

## Constraints

- No new outside dependency.
- The owner's vault, `FF Human`, is the owner's. No test and no development run writes to it. Tests and trial runs
  use scratch vaults, through `FF_HUMAN_VAULT` and `FF_CLAUDE_VAULT`.
- A trial run of the Deck never shows its overlay on the owner's screen. It draws the overlay to a picture file.
- The Big Board also uses the "board shows" state today, and it belongs to no project. It stays a thing of its own,
  with no position.

## Left to the builder

- The names and shapes in the code.
- The exact look of the application card, of its line of positions, and of the tab below a project card, in the
  style of the cards that are there.
- The exact words of the messages.
- How the views move, in the style of the moves that are there.
- Which tests to write. The reading of the files (the lookup order, an unknown word, an app in two positions, letter
  case, the new name with a project's new name) is in `FFCore` and gets unit tests.

## What comes after

The window card: a new word for a position, for real apps that the Deck opens and puts in position. It gets its own
design. That design starts with two open questions: how the Deck gets a new window from each app, and what happens
to one project's windows when the owner goes to a different project.
