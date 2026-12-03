import Foundation
import Testing
@testable import FFCore

private func fm_remove(_ path: String) throws { try FileManager.default.removeItem(atPath: path) }

private func write(_ text: String, _ path: String) throws {
    try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try text.write(toFile: path, atomically: true, encoding: .utf8)
}

/// Two vault folders that do not exist yet, inside a new temp folder.
private func tempVaults() throws -> Vaults {
    let root = URL(fileURLWithPath: try makeTempDir())
    return Vaults(human: root.appendingPathComponent("FF Human"), claude: root.appendingPathComponent("FF Claude"))
}

@Test func noteHasPropertiesGroupsAndText() {
    let note = ProjectNote(markdown: """
        ---
        type: project
        # status: active | paused | completed
        status: "paused"
        path: ~/Code/my project
        due:
        ---
        Intro line.

        ## Links
        - [Board](https://example.com/board) for the sprint
        - https://example.com/bare
        - [ ] not a link
        ## Empty
        ## Notes
        ### Sub heading
        Some text.
        """)
    #expect(note.properties == ["type": "project", "status": "paused", "path": "~/Code/my project"])
    #expect(note.sections.map(\.title) == ["", "Links", "Notes"])
    #expect(note.sections[0].lines == [.text("Intro line.")])
    #expect(note.sections[1].resources.map(\.label) == ["Board", "https://example.com/bare"])
    // The text around a link is the small line below it, without the dash that joined the two.
    #expect(note.sections[1].resources.map(\.detail) == ["for the sprint", ""])
    #expect(Resource(item: "[Headline](https://example.com/a) — Reuters · 28 Nov")?.detail == "Reuters · 28 Nov")
    #expect(note.sections[1].resources.map(\.kind) == [.url, .url])
    #expect(note.sections[1].lines.last == .item(marker: "☐", text: "not a link", indent: 0))
    #expect(note.sections[2].lines == [.heading(level: 3, text: "Sub heading"), .text("Some text.")])
}

@Test func markdownStaysInTheOrderWritten() {
    let note = ProjectNote(markdown: """
        ## Links
        - site.example
         - [repo](https://example.com/repo)
        \t- **Live** [site](https://site.example) now
        \t\t1. deeper
        - see [a](https://a.example) and [b](https://b.example)
        - ![picture|200](https://example.com/p.png)
        - [x] done
        ![[shots/Screen one.png|300]]
        ![[Some note]]

        | Name | Link \\| more |
        |:--|--:|
        | **a** | [x](https://x.example) |
        | b |
        after the table

        > quoted

        ---
        ```
        ## not a heading
          - [not](a-link)
        ```
        """)
    var site = Resource(label: "site", target: "https://site.example")
    site.detail = "**Live** now"
    #expect(note.sections.count == 1)
    #expect(note.sections[0].lines == [
        .item(marker: "•", text: "site.example", indent: 0),
        .resource(Resource(label: "repo", target: "https://example.com/repo"), indent: 1),
        .resource(site, indent: 2),
        .item(marker: "1.", text: "deeper", indent: 3),
        .item(marker: "•", text: "see [a](https://a.example) and [b](https://b.example)", indent: 0),
        .image(alt: "picture", target: "https://example.com/p.png", indent: 0),
        .item(marker: "☑", text: "done", indent: 0),
        .image(alt: "Screen one.png", target: "shots/Screen one.png", indent: 0),
        .text("![[Some note]]"),
        .text(""),
        .table(header: ["Name", "Link | more"], align: [.left, .right], rows: [["**a**", "[x](https://x.example)"], ["b"]]),
        .text("after the table"),
        .text(""),
        .quote("quoted"),
        .text(""),
        .rule,
        .code("## not a heading"),
        .code("  - [not](a-link)"),
    ])
    #expect(note.sections[0].resources.map(\.label) == ["repo", "site"])
}

@Test func wikilinksAreNotes() {
    let note = ProjectNote(markdown: "## Links\n- [[Plan]]\n- [[Ideas/Big one#Part 2|The big one]]\n- [Rel](Some%20Note.md)")
    let links = note.sections[0].resources
    #expect(links.map(\.kind) == [.note, .note, .note])
    #expect(links.map(\.label) == ["Plan", "The big one", "Rel"])
    #expect(links.map(\.location) == ["Plan", "Ideas/Big one", "Some Note"])
}

@Test func kindComesFromTheTarget() throws {
    let dir = try makeTempDir()
    let repo = dir + "/a repo (old)"
    try FileManager.default.createDirectory(atPath: repo + "/.git", withIntermediateDirectories: true)
    try write("x", dir + "/file.txt")

    #expect(Resource(label: "", target: dir).kind == .folder)
    #expect(Resource(label: "", target: dir + "/file.txt").kind == .file)
    #expect(Resource(label: "", target: dir + "/missing.txt").kind == .file)
    #expect(Resource(label: "", target: "<\(repo)>") == Resource(label: repo, target: repo))
    let encoded = Resource(label: "r", target: VaultSetup.fileLink(repo))
    #expect(encoded.kind == .repo)
    #expect(encoded.location == repo)
    #expect(Resource(label: "", target: "~").location == NSHomeDirectory())
    #expect(Resource(label: "", target: "mailto:a@example.com").kind == .other)
    #expect(Resource(label: "", target: "HTTPS://example.com").kind == .url)
}

@Test func importedNoteReadsBackTheSame() throws {
    let dir = try makeTempDir()
    try write("x", dir + "/docs/Plan (v2).md")
    try FileManager.default.createDirectory(atPath: dir + "/code/.git", withIntermediateDirectories: true)
    let project = Project(name: "Demo", path: dir, keyFiles: ["docs/Plan (v2).md", "/etc/hosts"],
                          urls: [ProjectURL(url: "https://example.com/a_(b)", label: "Wiki [x]"), ProjectURL(url: "https://example.com")],
                          repos: ["code"], active: false, notes: "# Top\nBody\n## Second")
    let note = ProjectNote(markdown: project.noteMarkdown(order: 4))

    #expect(note.properties["status"] == "paused")
    #expect(note.properties["order"] == "4")
    #expect(note.properties["id"] == project.id.uuidString)
    #expect(Resource(label: "", target: note.properties["path"]!).location == dir)
    #expect(note.sections.map(\.title) == ["Files", "Repos", "Links", "Notes"])
    #expect(note.sections[0].resources.map(\.location) == [dir + "/docs/Plan (v2).md", "/etc/hosts"])
    #expect(note.sections[0].resources.map(\.label) == ["docs/Plan (v2).md", "hosts"])
    #expect(note.sections[1].resources.map(\.kind) == [.repo])
    #expect(note.sections[2].resources.map(\.label) == ["Wiki (x)", "https://example.com"])
    #expect(note.sections[2].resources[0].location == "https://example.com/a_%28b%29")
    #expect(note.sections[3].lines == [.heading(level: 3, text: "Top"), .text("Body"), .heading(level: 4, text: "Second")])
}

@Test func setupMakesBothVaultsOnceAndNeverOverwrites() throws {
    let vaults = try tempVaults()
    let config = Config(projects: [Project(name: "One", path: nil), Project(name: "A/B: two", path: nil)])

    #expect(try VaultSetup.run(vaults, config: config) == ["One", "A-B- two"])
    let fm = FileManager.default
    for path in ["AGENTS.md", "CLAUDE.md", "Templates/Project.md", ".claude/settings.json", "Projects/One.md", "Projects/A-B- two.md"] {
        #expect(fm.fileExists(atPath: vaults.human.appendingPathComponent(path).path), "human \(path)")
    }
    for path in ["AGENTS.md", "CLAUDE.md", "Backgrounds", "Themes", "Scheduled", "Projects", ".claude/settings.json"] {
        #expect(fm.fileExists(atPath: vaults.claude.appendingPathComponent(path).path), "claude \(path)")
    }
    let settings = try String(contentsOf: vaults.claude.appendingPathComponent(".claude/settings.json"), encoding: .utf8)
    #expect(settings.contains("\"Edit(/\(vaults.human.path)/**)\""))
    _ = try JSONSerialization.jsonObject(with: Data(settings.utf8))

    // A second run changes nothing, even after the owner edits and deletes notes.
    let one = vaults.human.appendingPathComponent("Projects/One.md")
    try "mine".write(to: one, atomically: true, encoding: .utf8)
    try fm.removeItem(at: vaults.human.appendingPathComponent("Projects/A-B- two.md"))
    #expect(try VaultSetup.run(vaults, config: config) == [])
    #expect(try String(contentsOf: one, encoding: .utf8) == "mine")
    #expect(try fm.contentsOfDirectory(atPath: vaults.human.appendingPathComponent("Projects").path) == ["One.md"])
}

@Test func setupNeedsTheParentFolder() throws {
    let missing = URL(fileURLWithPath: try makeTempDir()).appendingPathComponent("no/such")
    let vaults = Vaults(human: missing.appendingPathComponent("H"), claude: missing.appendingPathComponent("C"))
    #expect(throws: FFError.notADirectory(missing.path)) { try VaultSetup.run(vaults, config: Config()) }
    #expect(!FileManager.default.fileExists(atPath: missing.path))
}

@Test func cardsMergeBothVaultsInOrder() throws {
    let vaults = try tempVaults()
    try write("---\norder: 2\n---\n## Links\n- [a](https://a.example)", vaults.human.path + "/Projects/Beta.md")
    try write("---\norder: 1\nicon: hammer\n---", vaults.human.path + "/Projects/Zed.md")
    try write("---\nstatus: completed\n---", vaults.human.path + "/Projects/Done.md")
    try write("## Ideas\n- [b](https://b.example)", vaults.claude.path + "/Projects/beta.md")
    try write("---\nicon: star\n---", vaults.claude.path + "/Projects/Alpha.md")
    try write("not a project", vaults.human.path + "/Projects/readme.txt")

    let cards = vaults.loadCards()
    #expect(cards.map(\.name) == ["Zed", "Beta", "Alpha"])
    #expect(cards[1].human?.sections.map(\.title) == ["Links"])
    #expect(cards[1].claude?.sections.map(\.title) == ["Ideas"])

    // The notes in `Web/` of the owner's vault are web cards. The first heading names the card; a note with no
    // heading has its file name. One with the name of another card is left out, and `Web/` in the AI's vault makes no card.
    try write("# Reading\n- [Start](https://example.com)\n- [More](https://more.example.org)\n", vaults.human.path + "/Web/pages-1.md")
    try write("- [Start](https://example.com)\n", vaults.human.path + "/Web/No heading.md")
    try write("# Zed\n- [Start](https://example.com)\n", vaults.human.path + "/Web/pages-2.md")
    try write("# From an AI\n- [Bad](https://evil.example)\n", vaults.claude.path + "/Web/From an AI.md")
    let withWeb = vaults.loadCards()
    #expect(withWeb.map(\.name) == ["Zed", "Beta", "Alpha", "No heading", "Reading"])
    #expect(withWeb.map(\.isWeb) == [false, false, false, true, true] && withWeb[4].webTabs.map(\.name) == ["Start", "More"])
    #expect(withWeb[4].noteName == "pages-1" && withWeb[3].noteName == "No heading")
    #expect(withWeb[0].isProject && !withWeb[4].isProject)
    try FileManager.default.removeItem(atPath: vaults.human.path + "/Web")
    try FileManager.default.removeItem(atPath: vaults.claude.path + "/Web")
    #expect(cards[2].human == nil)
    #expect(cards[2].property("icon") == "star")
    #expect(Vaults(human: vaults.claude, claude: vaults.human).loadCards().count == 3)
}

@Test func projectNotesGetAnIDOneTime() throws {
    let id = UUID()
    // After the type line; else first; an empty id line gets the value; no properties: they are made.
    #expect(Vaults.addingID(id, to: "---\ntype: project\nstatus: active\n---\n## Files\n") == "---\ntype: project\nid: \(id.uuidString)\nstatus: active\n---\n## Files\n")
    #expect(Vaults.addingID(id, to: "---\nstatus: active\n---\nText") == "---\nid: \(id.uuidString)\nstatus: active\n---\nText")
    #expect(Vaults.addingID(id, to: "---\ntype: project\nid:\n---\n") == "---\ntype: project\nid: \(id.uuidString)\n---\n")
    #expect(Vaults.addingID(id, to: "## Files\n- a\n") == "---\nid: \(id.uuidString)\n---\n## Files\n- a\n")
    #expect(Vaults.addingID(id, to: "---\r\ntype: project\r\n---\r\nA\r\n") == "---\r\ntype: project\r\nid: \(id.uuidString)\r\n---\r\nA\r\n")

    let vaults = try tempVaults()
    let folder = vaults.human.path + "/Projects"
    let known = UUID(), kept = UUID()
    try write("---\ntype: project\norder: 2\n---\n## Notes\n--- a rule, not properties\n", folder + "/Known.md")
    try write("---\ntype: project\n---\n", folder + "/New.md")
    try write("---\nid: \(kept.uuidString)\n---\n", folder + "/Has one.md")
    try write("not a note", folder + "/readme.txt")
    #expect(try vaults.addIDs { $0 == "Known" ? known : nil } == ["Known", "New"])
    let cards = Dictionary(uniqueKeysWithValues: vaults.loadCards().map { ($0.name, $0) })
    #expect(cards["Known"]?.property("id") == known.uuidString)
    #expect(UUID(uuidString: cards["New"]?.property("id") ?? "") != nil)
    #expect(cards["Has one"]?.property("id") == kept.uuidString)
    // Only the one line is new.
    #expect(try String(contentsOfFile: folder + "/Known.md", encoding: .utf8) == "---\ntype: project\nid: \(known.uuidString)\norder: 2\n---\n## Notes\n--- a rule, not properties\n")
    // A second time changes nothing.
    #expect(try vaults.addIDs { _ in UUID() }.isEmpty)
    #expect(cards["Known"]?.projectID(in: Config()) == known)
}

@Test func vaultsAreWhereTheOwnerChose() throws {
    let dir = try makeTempDir()
    let settings = URL(fileURLWithPath: dir + "/config/deck.json"), old = URL(fileURLWithPath: dir + "/Dropbox")
    // Nothing chosen and no vaults from before: the app must ask. Until then the place is Dropbox.
    #expect(Vaults.chosenFolder(settings: settings) == nil)
    #expect(Vaults.needsFolder(environment: [:], settings: settings, firstFolder: old))
    #expect(Vaults.resolve(environment: [:], settings: settings) == Vaults(in: Vaults.firstFolder))

    // A choice is kept, with `~` for the home folder, and read back.
    let home = FileManager.default.homeDirectoryForCurrentUser
    try Vaults.choose(home.appendingPathComponent("My Files/Deck"), settings: settings)
    #expect(try String(contentsOf: settings, encoding: .utf8).contains("~"))
    #expect(Vaults.chosenFolder(settings: settings)?.path == home.path + "/My Files/Deck")
    #expect(Vaults.resolve(environment: [:], settings: settings).claude.path == home.path + "/My Files/Deck/FF Claude")
    #expect(!Vaults.needsFolder(environment: [:], settings: settings, firstFolder: old))

    // The file keeps its other values: the terminal app stays when the folder changes, and the other way round.
    try Vaults.set("terminal", to: "iterm", settings: settings)
    try Vaults.choose(home.appendingPathComponent("My Files/Deck"), settings: settings)
    #expect(Vaults.terminal(settings: settings, config: nil) == .iterm)
    #expect(Vaults.chosenFolder(settings: settings)?.path == home.path + "/My Files/Deck")
    // A new terminal in the Deck runs the owner's start command, with a session name for the project and the tab.
    #expect(Vaults.terminalStart(project: "Work", tab: 1, settings: settings) == nil)
    try Vaults.set("terminalStart", to: "herdr --session {session}", settings: settings)
    #expect(Vaults.terminalStart(project: "Frequent Finder", tab: 1, settings: settings) == "herdr --session frequent-finder")
    #expect(Vaults.terminalStart(project: "Today's Daily Briefing", tab: 3, settings: settings) == "herdr --session today-s-daily-briefing-3")
    // The name has only small letters, digits and "-": nothing that a shell reads in a special way.
    #expect(Vaults.sessionName(project: "a; rm -rf ~ $(x) `y` \"z\"", tab: 1) == "a-rm-rf-x-y-z")
    #expect(Vaults.sessionName(project: "日本", tab: 2) == "project-2")
    try Vaults.set("terminalStart", to: nil, settings: settings)

    // With no value of its own, the Deck uses the terminal of the old project list, else Terminal.
    try Vaults.set("terminal", to: nil, settings: settings)
    #expect(Vaults.terminal(settings: settings, config: Config(terminal: .iterm)) == .iterm)
    #expect(Vaults.terminal(settings: settings, config: nil) == .terminal)

    // The test variables win over the choice.
    let test = Vaults.resolve(environment: ["FF_HUMAN_VAULT": "/tmp/h", "FF_CLAUDE_VAULT": "~/c"], settings: settings)
    #expect(test.human.path == "/tmp/h" && test.claude.path == home.path + "/c")

    // Vaults that are in the old place from before are kept there, with no question.
    let fresh = URL(fileURLWithPath: dir + "/other/deck.json")
    try write("x", old.path + "/FF Human/AGENTS.md")
    #expect(!Vaults.needsFolder(environment: [:], settings: fresh, firstFolder: old))
    #expect(Vaults.chosenFolder(settings: fresh)?.path == old.path)
    #expect(!Vaults.needsFolder(environment: ["FF_HUMAN_VAULT": "/tmp/h"], settings: URL(fileURLWithPath: dir + "/none.json"), firstFolder: URL(fileURLWithPath: dir + "/none")))
}

@Test func themeNamesThePictureOfEachCard() throws {
    let vaults = try tempVaults()
    let root = vaults.claude.path
    try write("x", root + "/Backgrounds/Space/blue marble.jpg")
    try write("x", root + "/Backgrounds/Art/boats.jpg")
    try write("""
        ---
        type: theme
        ---
        Words before the first group are not a card.

        ## Maritime
        Earth from space.
        ![Blue Marble](Backgrounds/Space/blue%20marble.jpg)
        ![A second picture is not used](Backgrounds/Art/boats.jpg)

        ## No File
        ![Gone](Backgrounds/Space/gone.jpg)

        ## No Picture
        Only words.
        """, root + "/Themes/Space.md")
    try write("## Maritime\n![[boats.jpg]]\n", root + "/Themes/Art.md")
    // No settings file: no theme.
    #expect(vaults.themePictures().isEmpty)
    try write("---\ntheme: Space\n---\n", root + "/Settings.md")
    #expect(vaults.themePictures().mapValues(\.lastPathComponent) == ["maritime": "blue marble.jpg"])
    try write("---\ntheme: Art\n---\n", root + "/Settings.md")
    #expect(vaults.themePictures().mapValues(\.lastPathComponent) == ["maritime": "boats.jpg"])
    try write("---\ntheme: Not A Theme\n---\n", root + "/Settings.md")
    #expect(vaults.themePictures().isEmpty)

    // A note's own picture wins over the theme. A picture that is not there does not.
    try write("---\ntheme: Space\n---\n", root + "/Settings.md")
    try write("x", root + "/Backgrounds/Weather/rain.jpg")
    let own = ProjectCard(name: "Maritime", claude: ProjectNote(markdown: "---\npicture: Backgrounds/Weather/rain.jpg\n---\n"))
    let gone = ProjectCard(name: "Maritime", claude: ProjectNote(markdown: "---\npicture: Backgrounds/Weather/snow.jpg\n---\n"))
    let noon = try #require(Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now))
    let evening = try #require(Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now))
    #expect(vaults.pictures(for: [own], at: noon).mapValues(\.lastPathComponent) == ["": "blue marble.jpg", "maritime": "rain.jpg"])
    #expect(vaults.pictures(for: [gone], at: noon).mapValues(\.lastPathComponent) == ["": "blue marble.jpg", "maritime": "blue marble.jpg"])

    // At night the `-night` file next to a picture is used, when there is one.
    #expect(vaults.pictures(for: [own], at: evening).mapValues(\.lastPathComponent) == ["": "blue marble.jpg", "maritime": "rain.jpg"])
    try write("x", root + "/Backgrounds/Weather/rain-night.jpg")
    #expect(vaults.pictures(for: [own], at: evening).mapValues(\.lastPathComponent) == ["": "blue marble.jpg", "maritime": "rain-night.jpg"])
    #expect(vaults.pictures(for: [own], at: noon).mapValues(\.lastPathComponent) == ["": "blue marble.jpg", "maritime": "rain.jpg"])

    // The top level has the theme too: the Today card ("") and a card with no note of the owner's take one of the
    // theme's pictures when they have no group of their own. A project card with no group has no picture.
    let news = ProjectCard(name: "News", claude: ProjectNote(markdown: "## Links\n"))
    let work = ProjectCard(name: "Work", human: ProjectNote(markdown: "## Links\n"))
    #expect(vaults.pictures(for: [news, work], at: noon).mapValues(\.lastPathComponent) == ["": "blue marble.jpg", "news": "blue marble.jpg"])

    // The Today card takes the picture of the theme's `## Today` group.
    try write("x", root + "/Backgrounds/Space/dawn.jpg")
    try write("## Maritime\n![Blue Marble](Backgrounds/Space/blue%20marble.jpg)\n\n## Today\n![Dawn](Backgrounds/Space/dawn.jpg)\n", root + "/Themes/Dawn.md")
    try write("---\ntheme: Dawn\n---\n", root + "/Settings.md")
    #expect(vaults.pictures(for: [work], at: noon).mapValues(\.lastPathComponent) == ["": "dawn.jpg"])
    try fm_remove(root + "/Themes/Dawn.md")
    try write("---\ntheme: Space\n---\n", root + "/Settings.md")

    // Two themes: `theme` is for the project cards, and `cards-theme` for the top level.
    let boat = ProjectCard(name: "Maritime", human: ProjectNote(markdown: "## Links\n"))
    try write("---\ntheme: Space\ntwo-themes: yes\ncards-theme: Art\n---\n", root + "/Settings.md")
    #expect(vaults.usesTwoThemes() && vaults.currentTheme() == "Space" && vaults.currentTheme(top: true) == "Art")
    #expect(vaults.pictures(for: [news, boat], at: noon).mapValues(\.lastPathComponent) == ["": "boats.jpg", "news": "boats.jpg", "maritime": "blue marble.jpg"])
    // The theme menu of each level writes its own line.
    try vaults.setTheme("Space", top: true)
    try vaults.setTheme("Art")
    #expect(vaults.currentTheme() == "Art" && vaults.currentTheme(top: true) == "Space")
    // With one theme, `cards-theme` is not used, and the top level's menu writes `theme`.
    try write("---\ntheme: Space\ntwo-themes: no\ncards-theme: Art\n---\n", root + "/Settings.md")
    #expect(!vaults.usesTwoThemes() && vaults.currentTheme(top: true) == "Space")
    try vaults.setTheme("Art", top: true)
    #expect(vaults.currentTheme() == "Art")
    try write("---\ntheme: Space\n---\n", root + "/Settings.md")

    // A theme with `pictures: none` gives no card a picture, also when it has a group for the card.
    // A card's own picture stays.
    try write("---\ntype: theme\npictures: none\n---\n## Maritime\n![[boats.jpg]]\n", root + "/Themes/Plain.md")
    try write("---\ntheme: Plain\n---\n", root + "/Settings.md")
    #expect(vaults.pictures(for: [gone], at: noon).isEmpty)
    #expect(vaults.pictures(for: [own], at: noon).mapValues(\.lastPathComponent) == ["maritime": "rain.jpg"])
    try fm_remove(root + "/Themes/Plain.md")

    // The switcher lists the theme notes and writes only the `theme` line.
    #expect(vaults.themeNames() == ["Art", "Space"])
    try write("---\nother: kept\ntheme: Art\n---\nWords.\n", root + "/Settings.md")
    try vaults.setTheme("Space")
    #expect(try String(contentsOfFile: root + "/Settings.md", encoding: .utf8) == "---\nother: kept\ntheme: Space\n---\nWords.\n")
    #expect(vaults.currentTheme() == "Space")
    try FileManager.default.removeItem(atPath: root + "/Settings.md")
    try vaults.setTheme("Art")
    #expect(vaults.currentTheme() == "Art")
}

@Test func picturesAreFoundLikeObsidianFindsThem() throws {
    let vault = URL(fileURLWithPath: try makeTempDir())
    try write("x", vault.path + "/Attachments/deep/Screen one.png")
    try write("x", vault.path + "/.obsidian/hidden.png")
    #expect(Vaults.pictureURL("Screen one.png", in: vault)?.path.hasSuffix("/Attachments/deep/Screen one.png") == true)
    #expect(Vaults.pictureURL("Attachments/deep/Screen%20one.png", in: vault)?.lastPathComponent == "Screen one.png")
    #expect(Vaults.pictureURL("hidden.png", in: vault) == nil)
    #expect(Vaults.pictureURL("missing.png", in: vault) == nil)
    #expect(Vaults.pictureURL("https://example.com/p.png", in: vault)?.host == "example.com")
    #expect(Vaults.pictureURL("/tmp/p.png", in: vault)?.path == "/tmp/p.png")
}

@Test func obsidianLinkEscapesNames() {
    let url = Vaults.obsidianURL(vault: URL(fileURLWithPath: "/tmp/FF Human"), file: "Projects/R&D plan")
    #expect(url == "obsidian://open?vault=FF%20Human&file=Projects/R%26D%20plan")
    #expect(Vaults.obsidianURL(vault: URL(fileURLWithPath: "/tmp/FF Claude")) == "obsidian://open?vault=FF%20Claude")
}

@Test func stableHashIsFNV1a() {
    #expect(stableHash("") == 0xcbf2_9ce4_8422_2325)
    #expect(stableHash("a") == 0xaf63_dc4c_8601_ec8c)
}

@Test func extendedBlocksAreRead() {
    let note = ProjectNote(markdown: """
        ## Notes
        ### My Great Heading {#custom-id}
        - [Go to the heading](#custom-id)
        | L | C | R |
        | :--- | :----: | ---: |
        | a | b | c |
        ~~~json
        ## not a heading
        ```
        ~~~
        Water,[^1] and more.[^bignote]

        [^1]: The first footnote.
        [^bignote]: The second.

        First Term
        : The definition.

        Second Term
        : One definition.
        : Another definition.
        ## After
        text
        """)
    #expect(note.sections.map(\.title) == ["Notes", "After"])
    #expect(note.sections[0].lines == [
        .heading(level: 3, text: "My Great Heading", id: "custom-id"),
        .item(marker: "•", text: "[Go to the heading](#custom-id)", indent: 0),
        .table(header: ["L", "C", "R"], align: [.left, .center, .right], rows: [["a", "b", "c"]]),
        .code("## not a heading"),
        .code("```"),
        .text("Water,[^1] and more.[^bignote]"),
        .text(""),
        .footnote(id: "1", text: "The first footnote."),
        .footnote(id: "bignote", text: "The second."),
        .text(""),
        .term("First Term"),
        .definition("The definition."),
        .text(""),
        .term("Second Term"),
        .definition("One definition."),
        .definition("Another definition."),
    ])
}

@Test func extendedInlineBecomesAttributes() {
    let inline = ExtendedMarkdown.inline
    #expect(inline("these ==very **important** words==.") == "these ^[very **important** words](ff: 'mark').")
    #expect(inline("H~2~O and X^2^") == "H^[2](ff: 'sub')O and X^[2](ff: 'sup')")
    #expect(inline("<mark>a</mark> H<sub>2</sub>O X<sup>2</sup>") == "^[a](ff: 'mark') H^[2](ff: 'sub')O X^[2](ff: 'sup')")
    #expect(inline("==a ^2^==") == "^[a ^[2](ff: 'sup')](ff: 'mark')")
    #expect(inline("A footnote,[^1] and one more.[^big]") == "A footnote,^[1](ff: 'sup') and one more.^[big](ff: 'sup')")
    #expect(inline("Gone camping! :tent: So funny! :joy: :+1:") == "Gone camping! ⛺ So funny! 😂 👍")
    #expect(inline(":heavy_black_heart: :warning:") == "❤\u{FE0F} ⚠️")
    // These stay as written: strike-through, code, link targets, web addresses, escapes, unknown codes, times.
    for same in ["~~flat~~ round", "`H~2~O ==x== :tent:`", "[a](https://x.example/~u/==b==)", "https://x.example/~u~/a^b^",
                 "\\~not~ \\==so==", "at 10:30:45 :not_an_emoji: a == b", "about ~5 and ~6", "2 ^ 3 ^ 4"] {
        #expect(inline(same) == same)
    }
}

@Test func cardsFindTheirProjectInTheOldList() {
    let byName = Project(name: "By: Name", path: nil), renamed = Project(name: "Old name", path: nil)
    let config = Config(projects: [byName, renamed])
    // By the note's name, written as a file name; or by the note's `id` property after a rename.
    #expect(ProjectCard(name: "by- name").projectID(in: config) == byName.id)
    #expect(ProjectCard(name: "New name", human: ProjectNote(markdown: "---\nid: \(renamed.id.uuidString)\n---\n")).projectID(in: config) == renamed.id)
    #expect(ProjectCard(name: "Not in the list").projectID(in: config) == nil)
    // A web card is never a project: not by its name, and not by an `id` line that its note still has.
    let web = ProjectCard(name: "Old name", human: ProjectNote(markdown: "---\nid: \(UUID().uuidString)\nweb: https://example.com\n---\n"), isWeb: true)
    #expect(web.projectID(in: config) == nil)
    #expect(config.withCards([web]).projects.map(\.name) == ["By: Name", "Old name"])
    #expect(Config().withCards([web]).projects.isEmpty)
}

@Test func aCardKnowsWhatMakesIt() {
    let note = ProjectNote(markdown: "## Links\n")
    // The owner's note makes a project card, also when a prompt has the same name.
    #expect(ProjectCard(name: "Work", human: note, claude: note).kind(jobs: ["Work"]) == .project)
    #expect(ProjectCard(name: "AI News", claude: note).kind(jobs: ["ai news"]) == .prompt)
    #expect(ProjectCard(name: "Ideas", claude: note).kind(jobs: ["AI News"]) == .claude)
    // The job that wrote the card says what made it. An AI's note cannot name itself the owner's.
    #expect(ProjectCard(name: "Weather", claude: ProjectNote(markdown: "---\ntype: script\n---\n")).kind(jobs: ["Weather"]) == .script)
    #expect(ProjectCard(name: "News", claude: ProjectNote(markdown: "---\ntype: prompt\n---\n")).kind(jobs: []) == .prompt)
    #expect(ProjectCard(name: "Old", claude: ProjectNote(markdown: "---\ntype: project\n---\n")).kind(jobs: []) == .claude)

    // A web card is the owner's note in `Web/`. It is not a project. Each list item with one https link is a page,
    // in the order of the note; an address is a page one time.
    let page = ProjectCard(name: "Reading", human: ProjectNote(markdown: """
        # Reading
        Some words of my own.
        - [Start](https://www.example.com/start) the first page
        - [Not safe](http://plain.example.org)
        - [Start again](https://www.example.com/start)
        - [A file](file:///etc/hosts)
        - plain words
        - https://www.bare.example.org/path

        ## More
        - [Mail](https://mail.example.org)
        """), claude: ProjectNote(markdown: "## Links\n- [From the AI](https://ai.example.org)\n"), isWeb: true)
    #expect(page.kind(jobs: []) == .web && !page.isProject)
    #expect(page.webTabs.map(\.name) == ["Start", "bare.example.org", "Mail"])
    #expect(page.webTabs.map(\.address.absoluteString) == ["https://www.example.com/start", "https://www.bare.example.org/path", "https://mail.example.org"])
    // A note with no page is still a web card: the Deck says what is missing.
    let empty = ProjectCard(name: "Empty", human: ProjectNote(markdown: "# Empty\n- [Not safe](http://plain.example.org)\n"), isWeb: true)
    #expect(empty.kind(jobs: []) == .web && empty.webTabs.isEmpty)
    // A note in `Projects/` is a project, also with links in it. An AI's note cannot make a web card.
    #expect(ProjectCard(name: "Work", human: note).isProject)
    let project = ProjectCard(name: "C", human: ProjectNote(markdown: "- [One](https://one.example.org)\n"))
    #expect(project.isProject && project.kind(jobs: []) == .project && project.webTabs.isEmpty)
    let fake = ProjectCard(name: "Fake", claude: ProjectNote(markdown: "- [One](https://example.com)\n"))
    #expect(fake.kind(jobs: []) == .claude && fake.webTabs.isEmpty)

    // The first heading of a note names a web card.
    #expect(Vaults.firstHeading(in: "---\norder: 1\n---\nWords.\n```\n# In code\n```\n## Reading list ##\n# Later\n") == "Reading list")
    #expect(Vaults.firstHeading(in: "#NoSpace\n- [a](https://a.example)\n") == nil)
    #expect(Vaults.firstHeading(in: "") == nil)

    // A run by hand waits: 5 minutes for a script, 30 for a prompt.
    let now = Date(timeIntervalSince1970: 1_000_000)
    #expect(CardKind.script.minutesToWait(last: nil, now: now) == 0)
    #expect(CardKind.script.minutesToWait(last: now.addingTimeInterval(-10), now: now) == 5)
    #expect(CardKind.script.minutesToWait(last: now.addingTimeInterval(-250), now: now) == 1)
    #expect(CardKind.script.minutesToWait(last: now.addingTimeInterval(-300), now: now) == 0)
    #expect(CardKind.prompt.minutesToWait(last: now.addingTimeInterval(-300), now: now) == 25)
    #expect(CardKind.project.minutesToWait(last: now, now: now) == 0)
    // A prompt card with a finished task on it is out of date: it waits 5 minutes, not 30.
    #expect(CardKind.prompt.minutesToWait(last: now.addingTimeInterval(-300), now: now, gap: CardKind.staleGap) == 0)
    #expect(CardKind.prompt.minutesToWait(last: now.addingTimeInterval(-60), now: now, gap: CardKind.staleGap) == 4)
}

@Test func folderOfAnItemOnTheDisk() throws {
    let dir = try makeTempDir()
    try FileManager.default.createDirectory(atPath: dir + "/repo/.git", withIntermediateDirectories: true)

    #expect(Resource(label: "", target: dir).folder == dir)
    #expect(Resource(label: "", target: dir + "/repo").folder == dir + "/repo")
    #expect(Resource(label: "", target: dir + "/file.txt").folder == dir)
    #expect(Resource(label: "", target: "https://example.com").folder == nil)
    #expect(Resource(label: "", target: "Some Note").folder == nil)
}

@Test func sectionAsPlainText() {
    var repo = Resource(label: "the **repo**", target: "https://example.com/repo")
    repo.detail = "3 commits"
    let section = NoteSection(title: "Deck", lines: [
        .text("**Three** commits, see [[Notes|the notes]] and [the site](https://example.com)."),
        .item(marker: "•", text: "Added a `copy` button, ==new==", indent: 1),
        .resource(repo, indent: 0),
        .rule,
        .image(alt: "A picture", target: "a.png", indent: 0),
        .table(header: ["A", "B"], rows: [["1", "*2*"]]),
    ])
    #expect(section.plainText == "Deck\nThree commits, see the notes and the site.\n  • Added a copy button, new\nthe repo · 3 commits\nA\tB\n1\t2")
}
