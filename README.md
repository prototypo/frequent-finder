# frequent-finder

A macOS utility to keep track of current projects and their files. It lives in your menu bar and optionally opens windows.

Macs are much better at giving you the tools to manage information overload, or maybe I am just more familiar with the options. However, for years I have wanted a better way to cut through the noise of many concurrent projects, with many files, that are scattered across many file trees, repos, websites, etc. I have wanted a way to easily track my current projects including:

- Seeing git status at a glance
- A one-click place to open a Finder or terminal in the project directory
- A single project-context place to list relevant files, folders, repos, URLs, etc
- A CLI to drive the GUI, including marking projects active or inactive.
- Mark a project as "active" or "inactive". Inactive projects are hidden.

## How to use the GUI

- Click the menu bar icon to see your projects, each with a git status symbol
  (✓ clean, ✎ dirty, dashed circle = not a git repo), plus ↑N commits to push and
  ↓N to pull (as of the last `git fetch`).
- Click a project to open its window: open the folder in Finder, open Terminal or
  iTerm there, see the branch, open key files and links.
- A project can list git repositories (for a folder holding many repos). Each shows its own
  status; the menu sums them up. Settings → Find Repositories adds all repos up to 3 levels down.
- Open All Projects (in the menu) shows a resizable window with every project on the left and
  the selected one's details on the right. It shows a Dock icon while open, remembers its size,
  and reopens at launch if it was open when the app quit.
- Settings… (⌘,) edits projects, the terminal choice, Show in menu bar, and Open at login.
  If you hide the menu bar icon, open the app again from Finder or Spotlight to bring it back.
- Mark a project inactive (Settings → Active, or `ff deactivate`) to hide it from the menu and
  All Projects. Settings lists inactive projects in a collapsible group so you can turn them back on.
- In Settings, drag files, folders, or web links (from a browser's address bar) onto a project
  to add them. A folder with a `.git` inside is added as a git repository. Each project has Notes
  filling the bottom of its window and its settings. They show basic Markdown (headings, lists,
  bold, italic, code, links); click Edit to type. Changes are saved as you type.
- Frequent Finder opens links of the form `frequentfinder://project/<project id>`, so other apps
  (and `open` in Terminal) can link to a project.
- The `ff` command does the same from the command line.

| Menu | Project window |
| --- | --- |
| ![The menu bar menu, listing projects with their git status](docs/images/menu.png) | ![A project window with its folder, git status, key files and links](docs/images/project-window.png) |

![The All Projects window: projects on the left, the selected one's details on the right](docs/images/all-projects.png)

| Drag and drop in Settings | Markdown notes |
| --- | --- |
| ![Dragging a file onto a project in Settings, with the drop outline showing](docs/images/drag-and-drop.png) | ![The All Projects window with notes shown as Markdown below the project details](docs/images/notes.png) |

## Build and install

Needs macOS 15 or later and Xcode (or the Swift toolchain).

```bash
scripts/make-app.sh            # builds build/FrequentFinder.app and installs ~/.local/bin/ff
scripts/make-app.sh --install  # also copies the app to /Applications
```

Make sure `~/.local/bin` is on your `PATH`.

`~/.config/frequent-finder/device.json` names this Mac for the sync of the Kanban boards. It is created on first save. Do not copy it to another Mac.

## Command line

```
$ ff help
usage:
  ff list [--json]                      show all projects
  ff add <path> [--name "Name"] [--id UUID]  add a project (name defaults to the folder name)
  ff add --name "Name" [--id UUID]           add a project with no folder (only repos, files, links)
  ff remove <name>
  ff rename <name> <new-name>
  ff activate <name>                    show the project in the menu again (the default)
  ff deactivate <name>                  hide the project from the menu
  ff set-path <name> <path>
  ff set-path <name> --none             remove the project's folder
  ff file add <name> <file>...          add key files or folders (any location)
  ff file remove <name> <file>...
  ff repo add <name> <path>...          add git repositories with their own status
  ff repo remove <name> <path>...
  ff repo find <name>                   add every repository up to 3 levels below the project
  ff url add <name> <url> [--label "Label"]
  ff url remove <name> <url>
  ff notes <name>                       show the project's notes
  ff notes <name> "text"                replace the project's notes
  ff notes <name> --none                remove the project's notes
  ff terminal [terminal|iterm]          show or set the terminal app
  ff help

The projects are the notes in the Projects folder of the FF Human vault.
```

Each project has a fixed `id`, added automatically, so other tools can refer to it after a rename.

Project names are not case-sensitive. Errors exit with code 1, usage errors with code 2.

## The project list

The projects are the notes in `Projects/` of the owner's vault, `FF Human`: one note for each project. The file
`~/.config/frequent-finder/deck.json` says where the vault is. Frequent Finder, Frequent Finder Deck, `ff` and `pmt`
all read the projects from these notes. The two apps and `ff` change a note when a project changes, with a small
edit: all other text in the note stays. `ff` changes a note only when a person runs it at a terminal.

```
---
type: project
id: 6F9619FF-8B86-D011-B42D-00CF4FC964FF
status: active
order: 1
path: ~/code/frequent-finder
---
## Files
- [README.md](file:///Users/me/code/frequent-finder/README.md)
## Links
- [GitHub](https://github.com/me/frequent-finder)
## Notes
Free text.
```

The note's file name is the project's name. `status` is `active`, `paused` or `completed`; a paused project is not in
the menu. `order` is the project's place in the list. A list item with one link is a file, a repository or a link, by
what it opens. A file or a repository inside the project folder shows as a path from that folder.

An earlier version kept the list in `~/.config/frequent-finder/projects.json`. The first start of an app with the
notes gives that file the name `projects-moved-to-the-vault.json`. Nothing reads it after that.

## The application card

In Frequent Finder Deck, each project card has an application card one step below it. The application card has three
positions: left, right and down. Each position holds one app.

```
                [ Project card ]
                       |
[ left app ] -- [ application card ] -- [ right app ]
                       |
                 [ down app ]
```

The Deck's own apps are `board` (the project's Kanban board), `terminal` (the project's terminal) and `web` (the web
card of the project's links). A position can also hold a real app of this Mac: see "A real app at a position". You say which app is in which position in a note in your vault, `Applications/<Project name>.md`:

```
---
left: board
right: web
down: terminal
---
Any text. The application card shows it.
```

- `left`, `right` and `down` each take one word: `board`, `terminal`, `web` or `none`, or the name of a real app. `none` makes a position empty.
- `Applications/Default.md` has the same format. It is for every project with no file of its own.
- The three positions come from one file, as a set: the project's file when it names a position, else the default
  file, else the Deck's own layout, which is the one above. In the file that sets them, a position that is not named
  is empty.
- A file with no position gives only its text. Thus a project can have its own text and the default positions.
- An app can be in one position only. The card tells you when a file has a word it does not know, or an app in two positions.
- A list item with one link is a row on the card: Return opens it.
- A row that is a folder, a repository or a file has two buttons at its right. One opens the place in Finder. One opens
  a terminal there. For a file, Finder shows the file, and the terminal opens in the file's folder. A click on the name
  of a file opens it in its default app. A folder and a repository open only with their buttons, or with the keys:
  Return opens them in Finder, and Shift-Return opens a terminal. A project card has the same buttons and keys.
- On a card whose note has `columns: 2`, each panel has a copy button. It puts the panel's text on the clipboard, as
  plain text, for use in other apps.

| Where you are | Key | Where you go |
| --- | --- | --- |
| A project card | Shift-down | Its application card |
| The application card | Left, Right, Shift-down | The app in that position |
| The application card | Up, Down | A row of the card's text |
| The application card | Shift-up | The project card |
| An app | Shift-up | The application card |

On the application card, E opens its file in Obsidian, T changes the theme, L opens the Lightbox, and Esc hides the Deck.

The Deck reads these files from your vault only, never from the AI's vault, and it never writes them. When you give a
project a new name in the app or with `ff`, its application file gets the new name too.

### A real app at a position

A position can also hold a real app: an app on this Mac that is not a part of the Deck, such as Safari or iTerm. Write
the app's name in place of one of the Deck's words:

```
---
left: board
right: Safari
right window: own
down: terminal
---
```

- `right: Safari` puts Safari in the right position. The name is the name of the app in `/Applications`, without
  `.app`. Letter case does not count. The card tells you when no app with that name is on this Mac.
- `right window: own` says that the project has its own window of that app. It is the only word for now, and it is
  also what you get when the line is not there. `left window` and `down window` are the same for their positions.
- Apple's Terminal has the same name as the Deck's own terminal. Write `Terminal.app` for Apple's Terminal.

When you go to that position, the Deck makes one new window of the app for the project and puts it in the card's
place. macOS does not let one app draw the window of a different app in itself. Thus the window is the app's own
window, in front, with the keys and with the app's menus in the menu bar. The Deck is the background behind it, and
shows the project's name and the possible moves.

- Shift-up goes back to the application card. The real app does not get Shift-up while its window card shows.
- Control-Option-Space hides the Deck and shows it again at the same window.
- A click on the Deck's background brings the project's window to the front again.
- The window stays open when you go away, and the same window shows when you come back. Each project has its own
  window. The Deck never closes a window and never hides one: your windows are yours.
- When you close the window, or quit the app, the application card shows. The next visit makes a new window.
- Return on a row opens the item in the project's window, when a position of the project holds the app that opens
  the item. A link in the card's text does the same. If no position holds that app, the item opens outside the Deck
  and the Deck hides, as before.
- A link opens in the web card only when a file sets the positions, and one of them is `web`. A project with no
  application file and no default file opens its links in your browser, as before.
- In the web card, a page that has the keys now gives up Shift-up: it goes back to the application card.

The Deck needs the **Accessibility permission** for this. macOS asks for it the first time you go to a real app. You
can also give it in System Settings > Privacy & Security > Accessibility. macOS ties that permission to the app's
signature. `scripts/make-app.sh` signs the apps with your "Apple Development" certificate when this Mac has one
(Xcode > Settings > Accounts > Manage Certificates), and the permission then stays after each new build. With no
certificate, you must give the permission again after each build. `FF_SIGN_IDENTITY` names a different certificate.

The limits for now:

- Safari and iTerm are tested.
- The app must have the menu item "New Window" directly in a menu of its menu bar, with that English name. Xcode and
  Apple's Terminal do not work yet.
- The Deck does not move a window that is full screen. Take it out of full screen first.
- The Deck does not check on which desktop (Space) a window is.
- The Deck forgets its windows when it starts again. The windows stay open, and the next visit makes a new one.

## Development

```bash
swift test
swift scripts/make-icon.swift   # redraws Resources/AppIcon.icns
```

