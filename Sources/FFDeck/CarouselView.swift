import FFCore
import SwiftUI

let glide = Animation.timingCurve(0.16, 0.84, 0.26, 1, duration: 0.28)

/// The whole overlay: one big card in the middle, a dim one on each side, and the middle card's colours behind.
struct RootView: View {
    @Environment(DeckModel.self) private var model

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width, height = geo.size.height
            // "" is the Today card; a note cannot have an empty name.
            let names = [""] + model.cards.map(\.name)
            ZStack {
                Color.black
                art(for: model.card)
                    .scaleEffect(1.4)
                    .blur(radius: 80)
                    .opacity(0.6)
                    .id(model.index)
                    .transition(.opacity)
                // The cards are a layer of their own, and the swipe to the next project belongs to that layer only.
                // The Theme menu and the board are not inside it. A gesture over the whole overlay saw every
                // mouse press: after a menu, or a drag on the board, it did not let go.
                ZStack {
                ForEach(Array(names.enumerated()), id: \.element) { i, _ in
                    let slot = slot(of: i)
                    // The other level is off the screen: the project cards wait below the top level, and the top
                    // level is above the project cards. A change of level moves both, like the board.
                    let level = model.level(of: i).contains(model.index) ? 0 : model.onProjects ? -1 : 1
                    // Only the middle card and its neighbours are built; the next ones out stay ready, unseen.
                    if abs(slot) <= 2 {
                        CardView(card: i == 0 ? nil : model.cards[i - 1], isHero: slot == 0 && level == 0)
                            .frame(width: width * 0.68, height: height * 0.74)
                            .clipShape(.rect(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.5), radius: 40, x: 16, y: 30)
                            .saturation(slot == 0 ? 1 : 0.86)
                            .brightness(slot == 0 ? 0 : -0.18)
                            .opacity(model.coversCards || level != 0 ? 0 : slot == 0 ? 1 : abs(slot) == 1 ? 0.7 : 0)
                            .scaleEffect(slot == 0 ? 1 : 0.8)
                            .rotation3DEffect(.degrees(Double(-4 * slot)), axis: (0, 1, 0))
                            // The cards go up and out when the application card comes up from below.
                            .offset(x: CGFloat(slot) * width * 0.42, y: level != 0 ? CGFloat(level) * height * 0.6 : model.coversCards ? -height * 0.5 : 0)
                            .zIndex(slot == 0 ? 1 : 0)
                            .allowsHitTesting(level == 0)
                            .onTapGesture { model.tap(i) }
                    }
                }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 40).onEnded { drag in
                    if abs(drag.translation.width) > 52 { model.step(drag.translation.width < 0 ? 1 : -1) }
                })
                // The cards are out of sight while a thing below them shows, or the Big Board; they must not take the mouse.
                .allowsHitTesting(!model.coversCards)
                if model.showsLinks, let name = model.card?.name, let tabs = model.linkTabs[name] {
                    // The web card of this project's links comes in from its side, in place of the application card.
                    LinkCard(name: name, tabs: tabs)
                        .frame(width: width * 0.86, height: height * 0.8)
                        .clipShape(.rect(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.5), radius: 40, x: 16, y: 30)
                        .zIndex(3)
                        .transition(.move(edge: edge(of: .web)).combined(with: .opacity))
                }
                if let card = model.card, card.isProject {
                    let screen = CGSize(width: width, height: height)
                    // A tab below the middle card: the project's application card is "under" it. With a board, the
                    // tab shows the board's numbers.
                    Group {
                        if let board = model.board { BoardTab(columns: model.columns(of: board)) } else { NewBoardTab() }
                    }
                    .frame(width: width * 0.5)
                    .offset(y: height * 0.37 + BoardTab.height / 2)
                    .opacity(model.coversCards ? 0 : 1)
                    .allowsHitTesting(!model.coversCards)
                    .id(model.index)
                    .transition(.opacity)
                    // The application card waits below the screen and comes up in place of the cards. An app
                    // that shows pushes it out, away from the app's own side.
                    ApplicationCard(card: card)
                        .frame(width: width * 0.86, height: height * 0.8)
                        .clipShape(.rect(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.5), radius: 40, x: 16, y: 30)
                        .offset(applicationOffset(screen))
                        .opacity(model.below == .card ? 1 : 0)
                        .allowsHitTesting(model.below == .card)
                        .zIndex(3)
                        .id("applications \(model.index)")
                    // Each app waits off the screen on the side of its position, and comes in from there.
                    if let board = model.board {
                        let shows = model.below == .app(.board) && !model.bigBoard
                        BoardCard(name: card.name, columns: model.columns(of: board), art: art(for: card))
                            .frame(width: width * 0.86, height: height * 0.8)
                            .clipShape(.rect(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.5), radius: 40, x: 16, y: 30)
                            .offset(shows ? .zero : side(of: .board, screen))
                            .opacity(shows ? 1 : 0)
                            .allowsHitTesting(shows)
                            .zIndex(3)
                            .id("board \(model.index)")
                    }
                    // The project's terminal is here only when it was opened. It needs no board.
                    if let tabs = model.terminals[card.name], let shown = model.terminal(of: card.name) {
                        TerminalCard(name: card.name, tabs: tabs, shown: shown)
                            .frame(width: width * 0.86, height: height * 0.8)
                            .clipShape(.rect(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.5), radius: 40, x: 16, y: 30)
                            .offset(model.showsTerminal ? .zero : side(of: .terminal, screen))
                            .opacity(model.showsTerminal ? 1 : 0)
                            .allowsHitTesting(model.showsTerminal)
                            .zIndex(3)
                            .id("terminal \(card.name)")
                    }
                    // The window card of a real app: the Deck's part of it. The real window sits in front of it.
                    if let app = model.shownRealApp {
                        WindowCard(card: card, app: app)
                            .frame(width: width * 0.86, height: height * 0.8)
                            .clipShape(.rect(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.5), radius: 40, x: 16, y: 30)
                            .zIndex(3)
                            .transition(.move(edge: edge(of: .real(app))).combined(with: .opacity))
                    }
                } else if !model.onProjects {
                    // The top level: a tab says that the project cards are one level down.
                    if model.firstProject < model.count {
                        LevelTab(projects: model.count - model.firstProject)
                            .frame(width: width * 0.5)
                            .offset(y: height * 0.37 + BoardTab.height / 2)
                    }
                }
                if model.bigBoard {
                    // The Big Board comes up from below like a project's board. It has no card of its own.
                    BoardCard(name: "All projects", columns: model.bigColumns, art: art(for: nil), isBig: true)
                        .frame(width: width * 0.9, height: height * 0.8)
                        .clipShape(.rect(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.5), radius: 40, x: 16, y: 30)
                        .zIndex(3)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if !model.themes.isEmpty {
                    // In the top strip of the screen, which no card covers.
                    HStack(spacing: 8) {
                        // With two themes, the menu is for the level that shows.
                        Text(model.twoThemes ? (model.onProjects ? "Theme of the projects" : "Theme of the cards") : "Theme").opacity(0.7)
                        Picker("Theme", selection: Binding(get: { model.theme ?? "" }, set: { model.setTheme($0) })) {
                            // Shown when the settings file names no theme, or one that is gone.
                            if !model.themes.contains(model.theme ?? "") { Text("None").tag(model.theme ?? "") }
                            ForEach(model.themes, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .fixedSize()
                    }
                    .font(.system(size: 15))
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    // Above the cards, the board and the error message: nothing may cover the menu.
                    .zIndex(5)
                }
                if model.boardSetup != nil {
                    Color.black.opacity(0.55).contentShape(.rect).onTapGesture { model.boardSetup = nil }.zIndex(6)
                    BoardSetup(name: model.card?.name ?? "").zIndex(6)
                }
                if model.searchText != nil {
                    // Above the cards and the board, which are dim and take no clicks while the search is open.
                    Color.black.opacity(0.55).contentShape(.rect).onTapGesture { model.closeSearch() }.zIndex(6)
                    SearchView().zIndex(6)
                }
                if model.lightbox != nil {
                    // Above everything but the Theme menu's own layer: all cards, small.
                    Color.black.opacity(0.82).contentShape(.rect).onTapGesture { model.lightbox = nil }.zIndex(6).transition(.opacity)
                    LightboxView().zIndex(6).transition(.opacity)
                }
                if let error = model.error, model.searchText == nil, model.boardSetup == nil {
                    Text(error)
                        .font(.title3)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.red.opacity(0.85), in: .capsule)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, height * 0.05)
                        // Above the board, so a change that fails is never silent.
                        .zIndex(4)
                }
            }
            .animation(glide, value: model.index)
            .animation(glide, value: model.below)
            .animation(glide, value: model.bigBoard)
            .animation(glide, value: model.lightbox != nil)
        }
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .environment(\.openURL, OpenURLAction { url in
            model.openLink(url)
            return .handled
        })
    }

    /// Where an app waits off the screen: on the side of its position round the application card. An app with no
    /// position waits below.
    private func side(of app: DeckApp, _ screen: CGSize) -> CGSize {
        switch model.layout(of: model.card).position(of: app) {
        case .left: CGSize(width: -screen.width, height: 0)
        case .right: CGSize(width: screen.width, height: 0)
        case .down, nil: CGSize(width: 0, height: screen.height)
        }
    }

    /// The edge that the same app comes in from, for a view that is made when it shows.
    private func edge(of app: DeckApp) -> Edge {
        switch model.layout(of: model.card).position(of: app) {
        case .left: .leading
        case .right: .trailing
        case .down, nil: .bottom
        }
    }

    /// Where the application card is: in the middle when it shows, below the screen when the cards show, and
    /// pushed out by an app that shows, away from that app's side.
    private func applicationOffset(_ screen: CGSize) -> CGSize {
        switch model.below {
        case nil: return CGSize(width: 0, height: screen.height)
        case .card: return .zero
        case .app(let app):
            let from = side(of: app, screen)
            return CGSize(width: -from.width, height: -from.height)
        }
    }

    /// How many places card `i` is from the middle of its level, the short way round that level's ring.
    private func slot(of i: Int) -> Int {
        let count = model.level(of: i).count
        let distance = ((i - model.middle(ofLevelOf: i)) % count + count) % count
        return distance > count / 2 ? distance - count : distance
    }
}

@MainActor
func art(for card: ProjectCard?, in model: DeckModel) -> CardArt {
    // The Today card had the name "Scheduled". Its art keeps that name, so its colours stay as they were.
    CardArt(name: card?.name ?? "Scheduled", symbol: symbolName(for: card), image: model.art[card?.name ?? ""])
}

extension RootView {
    fileprivate func art(for card: ProjectCard?) -> CardArt { FrequentFinderDeck.art(for: card, in: model) }
}

/// One card, always filled with its project. `card` is nil for the Today card.
struct CardView: View {
    /// The title of the first card, which the app makes: today's events and tomorrow's.
    /// A theme still names its picture with the group `## Today`.
    static let firstCardName = "Today and Tomorrow"

    @Environment(DeckModel.self) private var model
    let card: ProjectCard?
    let isHero: Bool

    var body: some View {
        ZStack {
            let art = art(for: card, in: model)
            art
            // A picture is dimmed more than drawn art: white words on a painting's bright sky cannot be read.
            Color.black.opacity(art.image == nil ? 0.5 : 0.7)
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                Text(eyebrow)
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(2)
                    .opacity(0.7)
                Text(card?.name ?? Self.firstCardName)
                    .font(.system(size: 40, weight: .semibold))
                    .lineLimit(1)
                if card == nil {
                    AgendaView(today: model.agenda, tomorrow: model.tomorrow)
                    // A prompt or a script with no card yet: key R makes its card for the first time.
                    if isHero, !model.newJobs.isEmpty {
                        Spacer(minLength: 0)
                        Text("R  make the new \(model.newJobs.count == 1 ? "card" : "cards"): \(model.newJobs.joined(separator: ", "))")
                            .font(.system(size: 14))
                            .opacity(0.6)
                    }
                } else if let card, card.kind(jobs: model.jobs) == .web {
                    WebCardBody(name: card.name, tabs: card.webTabs, isHero: isHero)
                } else {
                    // A side card shows its project but takes no clicks: a click there brings it to the middle.
                    DetailView(groups: model.groups(of: card), twoColumns: card?.property("columns") == "2", allFromClaude: card?.human == nil, fromScript: card?.kind(jobs: model.jobs) == .script, canRun: model.canRun(card), isHero: isHero).allowsHitTesting(isHero)
                }
            }
            .padding(44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                // What makes the card: Project, Prompt, Script, Claude or Built in.
                Text(model.kind(of: card))
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.2), in: .capsule)
                    .accessibilityLabel("Card type: \(model.kind(of: card))")
                Button {
                    model.edit(card)
                } label: {
                    Image(systemName: "gearshape").font(.system(size: 22)).padding(10).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Edit in Obsidian")
                .accessibilityLabel("Edit \(card?.name ?? Self.firstCardName) in Obsidian")
            }
            .padding(16)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(card?.name ?? Self.firstCardName)
    }

    private var eyebrow: String {
        guard let card else {
            return "\(NSFullUserName())  ·  \(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))".uppercased()
        }
        if card.kind(jobs: model.jobs) == .web {
            // The site of the tab that shows, and how many tabs the card has.
            let tabs = card.webTabs
            guard !tabs.isEmpty else { return "WEB PAGE" }
            return (tabs[model.webTab(card.name, tabs)].address.host ?? "").uppercased() + (tabs.count > 1 ? "  ·  \(tabs.count) TABS" : "")
        }
        let items = [card.human, card.claude].compactMap { $0 }.flatMap(\.sections).map(\.resources.count).reduce(0, +)
        return (items == 1 ? "1 ITEM" : "\(items) ITEMS") + (card.property("status") == "paused" ? "  ·  PAUSED" : "")
            + (card.property("updated").map { "  ·  UPDATED \($0.uppercased())" } ?? "")
    }
}

/// A card's groups and rows. Only the middle card has a chosen row and takes the keys.
struct DetailView: View {
    @Environment(DeckModel.self) private var model
    let groups: [CardGroup]
    /// The note has `columns: 2`: its groups go side by side, in two columns.
    let twoColumns: Bool
    /// The card has no note of the owner's: one "From Claude" label at the bottom, not one on each group.
    let allFromClaude: Bool
    /// The owner's script made the card, so it is not "From Claude".
    let fromScript: Bool
    /// A prompt or a script makes the card: the keys line names key R.
    let canRun: Bool
    let isHero: Bool
    /// False on the application card: it has its own keys, and its own line for them.
    var showsKeys = true
    /// The group that the owner copied a moment ago: its copy button shows a check mark.
    @State private var copied: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // A wide group is above the others, over the whole width: the "Loose ends" of the repositories.
                        ForEach(groups.filter(\.isWide)) { looseEnds($0) }
                        if twoColumns, rest.count > 1 {
                            HStack(alignment: .top, spacing: 36) {
                                column(rest[..<split])
                                column(rest[split...])
                            }
                        } else {
                            column(rest[...])
                        }
                    }
                }
                .onChange(of: model.row) { _, row in
                    if isHero { withAnimation(glide) { proxy.scrollTo("row \(row)") } }
                }
                .onChange(of: model.anchor) { _, id in
                    guard isHero, let id else { return }
                    withAnimation(glide) { proxy.scrollTo("#\(id)", anchor: .top) }
                    model.anchor = nil
                }
            }
            if showsKeys {
            HStack(spacing: 16) {
                if allFromClaude, !fromScript { fromClaude }
                Spacer()
                Text("\(model.onProjects ? "⇧↑ cards     ← → project" : "← → card")     ↑ ↓ choose     ⏎ open     \(groups.hasPlaces ? "⇧⏎ terminal     " : "")E edit     \(canRun ? "R run again     " : "")T theme     / search     B big board     L lightbox     esc hide" + (webLinks ? "     space mark     W in the Deck     ⇧W all links" : ""))
                    .font(.system(size: 14))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .opacity(isHero ? 0.6 : 0)
            }
            }
        }
        .font(.system(size: 19))
    }

    /// The card is a project card with a web link: the keys line names the keys that open links in the Deck.
    private var webLinks: Bool {
        model.onProjects && groups.contains { $0.lines.contains { if case .resource(let resource, _) = $0.line { DeckModel.isWebLink(resource) } else { false } } }
    }

    /// The groups that are not wide: they go in one column, or in two.
    private var rest: [CardGroup] { groups.filter { !$0.isWide } }

    /// The first group of the right column: the left column takes groups until it has half of the lines.
    private var split: Int {
        let groups = rest
        let total = groups.map(\.lines.count).reduce(0, +)
        var seen = 0
        let half = groups.firstIndex { group in
            seen += group.lines.count
            return seen * 2 >= total
        }
        return min(groups.count - 1, (half ?? 0) + 1)
    }

    /// The repositories with open work, side by side over the whole width. Each has the old app's git marks:
    /// a symbol with a colour, and the state in words, so colour is never the only sign. Its two buttons open it in Finder
    /// or in a terminal. Return opens it in Finder, and Shift-Return in a terminal.
    private func looseEnds(_ group: CardGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(group.title.uppercased()).font(.system(size: 13, weight: .semibold)).tracking(1.5).opacity(0.65)
            if group.lines.isEmpty {
                Text(model.looseEndsChecked ? "Nothing. Every repository is clean, and every commit is pushed." : "Reading the repositories…")
                    .font(.system(size: 15))
                    .opacity(0.75)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 10, alignment: .leading)], alignment: .leading, spacing: 4) {
                ForEach(group.lines) { line in
                    if case .resource(let resource, _) = line.line {
                        let row = line.row ?? 0, status = model.git[resource.location]
                        HStack(spacing: 10) {
                            Image(systemName: GitMark.symbol(for: status))
                                .font(.system(size: 22))
                                .foregroundStyle(GitMark.color(for: status))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(resource.label).font(.system(size: 17, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                Text([resource.detail, status?.branch ?? "", GitMark.words(for: status)].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                                    .font(.system(size: 13))
                                    .opacity(0.75)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 0)
                            PlaceButtons(resource: resource)
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .background(.white.opacity(isHero && row == model.row ? 0.2 : 0), in: .rect(cornerRadius: 8))
                        .contentShape(.rect)
                        .id("row \(row)")
                        // A click chooses the repository. Its buttons open it.
                        .onTapGesture { model.row = row }
                        .accessibilityElement(children: .contain)
                        .accessibilityAddTraits(isHero && row == model.row ? .isSelected : [])
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.1), in: .rect(cornerRadius: 14))
    }

    private var fromClaude: some View {
        Text("From Claude")
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(.white.opacity(0.2), in: .capsule)
    }

    private func column(_ groups: ArraySlice<CardGroup>) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if rest.isEmpty { Text("Nothing here yet. Use the gear to add items in Obsidian.").opacity(0.8) }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        if let row = group.titleRow {
                            // The title names a project: it is a link to that project's card, and a row for the arrow keys.
                            HStack(spacing: 6) {
                                Text(group.title.uppercased()).tracking(1.5)
                                Image(systemName: "arrow.down.right.square").accessibilityHidden(true)
                                if group.titleIsPaused { Text("PAUSED").tracking(1.5).opacity(0.7) }
                            }
                            .opacity(0.85)
                            .padding(.vertical, 3)
                            .padding(.horizontal, 6)
                            .background(.white.opacity(isHero && row == model.row ? 0.2 : 0), in: .rect(cornerRadius: 6))
                            .padding(.horizontal, -6)
                            .contentShape(.rect)
                            .id("row \(row)")
                            .onTapGesture {
                                model.row = row
                                model.activate()
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(group.title)\(group.titleIsPaused ? ", paused" : ""). Go to the project card")
                            .accessibilityAddTraits(.isButton)
                        } else {
                            Text(group.title.uppercased()).tracking(1.5).opacity(0.65)
                        }
                        if group.fromClaude, !allFromClaude { fromClaude }
                        if twoColumns {
                            // Each panel of a card in two columns: its words go to the clipboard, for use in other apps.
                            Spacer(minLength: 0)
                            Button {
                                model.copy(group)
                                copied = group.id
                                Task {
                                    try? await Task.sleep(for: .seconds(1.5))
                                    if copied == group.id { copied = nil }
                                }
                            } label: {
                                Image(systemName: copied == group.id ? "checkmark" : "doc.on.doc").font(.system(size: 15)).frame(width: 34, height: 28)
                                    .background(.white.opacity(0.15), in: .rect(cornerRadius: 6)).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .help("Copy the text")
                            .accessibilityLabel(copied == group.id ? "Copied" : "Copy the text of \(group.title)")
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    // A group where every row has a small line is a list of headlines: its rows have no symbol.
                    // In any other group all rows have one, so their words start at the same place.
                    let symbols = group.lines.contains { if case .resource(let resource, _) = $0.line { resource.detail.isEmpty } else { false } }
                    ForEach(group.lines) { line in
                        LineView(line: line, vault: model.vault(group.fromClaude), isHero: isHero, symbols: symbols)
                    }
                }
                // In two columns each group is a panel, a card on the card.
                .padding(twoColumns ? 16 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(twoColumns ? 0.1 : 0), in: .rect(cornerRadius: 14))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One line of a note, shown as Markdown: a thing to open, a list item, a heading, a quote, code or text.
struct LineView: View {
    @Environment(DeckModel.self) private var model
    let line: CardLine
    /// The vault the note is in, for `[[links]]` in its text.
    let vault: URL
    let isHero: Bool
    /// The rows of this line's group show their symbol.
    let symbols: Bool

    var body: some View {
        switch line.line {
        case .resource(let resource, let indent):
            let row = line.row ?? 0
            // A task that was finished after the card was made: it stays, crossed out, until the card is made again.
            let done = DeckModel.taskID(of: resource).map { !model.isOpenTask($0) } ?? false
            RowView(label: inline(resource.label), detail: done ? AttributedString("Done") : resource.detail.isEmpty ? nil : inline(resource.detail), isDone: done, isMarked: isHero && model.markedLinks.contains(resource.location), kind: resource.kind, showsSymbol: symbols, isSelected: isHero && row == model.row, git: model.git[resource.location], place: resource.folder == nil ? nil : resource)
                .padding(.leading, CGFloat(indent) * 24)
                // Text, not the bare number: the groups and lines around it already use numbers as their
                // identity, and the scroll view would go to one of those instead.
                .id("row \(row)")
                .onTapGesture {
                    model.row = row
                    // A folder or a repository has no app of its own: a click chooses it, and its buttons open it.
                    if resource.kind != .folder, resource.kind != .repo { model.activate() }
                }
        case .item(let marker, let text, let indent):
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(marker).frame(minWidth: 28)
                Text(inline(text))
            }
            .padding(.leading, 12 + CGFloat(indent) * 24)
            .padding(.vertical, 3)
        case .heading(let level, let text, let id):
            // A "# " line is big text, for the one fact a group is about: the temperature on a weather panel.
            let heading = Text(inline(text))
                .font(.system(size: level == 1 ? 44 : level <= 3 ? 21 : 18, weight: level == 1 ? .medium : .semibold))
                .padding(.top, level == 1 ? 0 : 8)
            // A link to "#id" in the note's text goes here.
            if let id { heading.id("#\(id)") } else { heading }
        case .quote(let text):
            Text(inline(text)).italic().opacity(0.85).padding(.leading, 14).overlay(alignment: .leading) {
                Rectangle().frame(width: 3).opacity(0.4)
            }
        case .code(let text):
            Text(text.isEmpty ? " " : text).font(.system(size: 15, design: .monospaced)).opacity(0.9)
        case .rule:
            Divider().padding(.vertical, 6)
        case .table(let header, let align, let rows):
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 7) {
                GridRow {
                    ForEach(header.indices, id: \.self) { column in
                        let side = column < align.count ? align[column] : .left
                        Text(inline(header[column]))
                            .fontWeight(.semibold)
                            .gridColumnAlignment(side == .center ? .center : side == .right ? .trailing : .leading)
                    }
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(rows.indices, id: \.self) { row in
                    GridRow {
                        // A short row still fills every column.
                        ForEach(header.indices, id: \.self) { Text(inline($0 < rows[row].count ? rows[row][$0] : "")) }
                    }
                }
            }
            .font(.system(size: 17))
            .padding(.vertical, 6)
        case .image(let alt, let target, let indent):
            PictureView(alt: alt, target: target, vault: vault).padding(.leading, CGFloat(indent) * 24).padding(.vertical, 4)
        case .term(let text):
            Text(inline(text)).fontWeight(.semibold).padding(.top, 4)
        case .definition(let text):
            Text(inline(text)).font(.system(size: 18)).padding(.leading, 24)
        case .footnote(let id, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(id).font(.system(size: 12)).baselineOffset(5)
                Text(inline(text))
            }
            .font(.system(size: 15))
            .opacity(0.85)
        case .text(let text):
            Text(inline(text.isEmpty ? " " : text)).font(.system(size: text.isEmpty ? 8 : 18))
        }
    }

    /// Bold, italic, code, strike-through, links, highlight, subscript, superscript and emoji short codes;
    /// `[[Note]]` becomes a link into Obsidian. The text unchanged if it is not valid Markdown.
    private func inline(_ text: String) -> AttributedString {
        let linked = text.replacing(#/\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|([^\]]*))?\]\]/#) { match in
            "[\(match.2 ?? match.1)](<\(Vaults.obsidianURL(vault: vault, file: String(match.1)))>)"
        }
        let options = AttributedString.MarkdownParsingOptions(allowsExtendedAttributes: true, interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var styled = try? AttributedString(markdown: ExtendedMarkdown.inline(linked), including: \.deck, options: options) else {
            return AttributedString(text)
        }
        for run in styled.runs {
            let style = run[ExtendedStyle.self]
            if style == "mark" { styled[run.range].swiftUI.backgroundColor = .yellow.opacity(0.4) }
            if style == "sub" || style == "sup" {
                // ponytail: one size for every text size; scale from the line's own size if it looks wrong in headings.
                styled[run.range].swiftUI.font = .system(size: 12)
                styled[run.range].swiftUI.baselineOffset = style == "sub" ? -4 : 7
            }
        }
        return styled
    }
}

/// Git state as a symbol, a colour and words: the same marks as the old Frequent Finder app.
enum GitMark {
    static func symbol(for status: GitStatus?) -> String {
        guard let status else { return "circle.dashed" }
        return status.isDirty ? "pencil.circle" : "checkmark.circle"
    }

    static func color(for status: GitStatus?) -> Color {
        guard let status else { return .secondary }
        return status.isDirty ? .orange : .green
    }

    /// "clean", "3 changed, 2 to push, 1 to pull", ...
    static func words(for status: GitStatus?) -> String {
        guard let status else { return "" }
        var parts = [status.isDirty ? "\(status.changes) changed" : "clean"]
        if status.ahead > 0 { parts.append("\(status.ahead) to push") }
        if status.behind > 0 { parts.append("\(status.behind) to pull") }
        return parts.joined(separator: ", ")
    }
}

/// What `ExtendedMarkdown.inline` marks a piece of text with: "mark", "sub" or "sup".
enum ExtendedStyle: CodableAttributedStringKey, MarkdownDecodableAttributedStringKey {
    typealias Value = String
    static let name = "ff"
}

extension AttributeScopes {
    struct DeckAttributes: AttributeScope {
        let ff: ExtendedStyle
        let foundation: FoundationAttributes
        let swiftUI: SwiftUIAttributes
    }

    var deck: DeckAttributes.Type { DeckAttributes.self }
}

/// A picture from a note. It loads when its card comes near the middle.
// ponytail: no cache, so a picture is read again each time its card comes back; cache by file date if that is slow.
struct PictureView: View {
    let alt: String
    let target: String
    let vault: URL
    @State private var image: CGImage?
    @State private var isMissing = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: CGFloat(image.width), maxHeight: 300, alignment: .leading)
                    .clipShape(.rect(cornerRadius: 8))
                    .accessibilityLabel(alt)
            } else {
                Text(isMissing ? "Picture not found: \(target)" : " ").font(.system(size: 15)).opacity(0.7)
            }
        }
        .task(id: target) {
            let target = target, vault = vault
            // Off the main thread: the file can be online-only in Dropbox, or on the web.
            image = await Task.detached { () -> CGImage? in
                guard let url = Vaults.pictureURL(target, in: vault) else { return nil }
                return await decodeArt(url)
            }.value
            isMissing = image == nil
        }
    }
}

struct RowView: View {
    let label: AttributedString
    /// A small line below the label: a headline's source and date, for example.
    let detail: AttributedString?
    /// A finished task: its words are crossed out and dim.
    var isDone = false
    /// The owner marked the row with Space, to open it in the Deck with key W.
    var isMarked = false
    let kind: Resource.Kind
    let showsSymbol: Bool
    let isSelected: Bool
    let git: GitStatus?
    /// The row when it is on the disk: a folder, a repository or a file. It then has the two buttons at its right.
    var place: Resource? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            // A repository whose state is known has the git mark in place of its symbol: the same marks as "Loose ends".
            if showsSymbol, let git {
                gitMark(git).frame(width: 26)
            } else if showsSymbol {
                Image(systemName: symbol).frame(width: 26).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                // Three lines, so a headline can be read. The middle goes first: the end of a file name says the most.
                Text(label).fontWeight(detail == nil ? .regular : .medium).lineLimit(3).truncationMode(.middle)
                    .strikethrough(isDone)
                    .opacity(isDone ? 0.5 : 1)
                if let detail { Text(detail).font(.system(size: 14)).opacity(0.65).lineLimit(1) }
            }
            Spacer()
            if isMarked { Image(systemName: "checkmark.circle.fill").accessibilityLabel("Marked") }
            if let git {
                // The state in words, so colour is never the only sign: "main · 3 changed, 2 to push".
                Text([git.branch, GitMark.words(for: git)].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.system(size: 15))
                    .opacity(0.75)
                // In a group whose rows have no symbols, the mark is here.
                if !showsSymbol { gitMark(git) }
            }
            if let place { PlaceButtons(resource: place) }
        }
        .padding(.vertical, place == nil ? 8 : 4)
        .padding(.horizontal, 12)
        .background(.white.opacity(isSelected ? 0.2 : 0), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        // A row with buttons keeps them as buttons of their own for VoiceOver.
        .accessibilityElement(children: place == nil ? .combine : .contain)
        .accessibilityAddTraits(place == nil ? .isButton : [])
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The old app's git mark: an orange pencil for changed files, a green check mark for a clean repository.
    private func gitMark(_ status: GitStatus) -> some View {
        Image(systemName: GitMark.symbol(for: status)).foregroundStyle(GitMark.color(for: status)).accessibilityHidden(true)
    }

    private var symbol: String {
        switch kind {
        case .url: "globe"
        case .repo: "arrow.triangle.branch"
        case .folder: "folder"
        case .file: "doc"
        case .note: "note.text"
        case .other: "arrow.up.forward.app"
        }
    }
}

/// The two buttons at the right of a row that is on the disk: its folder in Finder, and a terminal there.
/// A folder and a repository open only with these. A file also opens in its default app, with a click on its name.
struct PlaceButtons: View {
    @Environment(DeckModel.self) private var model
    let resource: Resource

    var body: some View {
        HStack(spacing: 6) {
            button("folder", resource.kind == .file ? "Show in Finder" : "Open in Finder", .finder)
            button("terminal", resource.kind == .file ? "Open a terminal in its folder" : "Open a terminal here", .terminal)
        }
    }

    private func button(_ symbol: String, _ help: String, _ place: DeckModel.Place) -> some View {
        Button {
            model.openPlace(resource, place)
        } label: {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 34, height: 28)
                .background(.white.opacity(0.15), in: .rect(cornerRadius: 6)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel("\(help): \(resource.label)")
    }
}

extension [CardGroup] {
    /// A row of these groups is on the disk: the keys line names Shift-Return, for a terminal.
    var hasPlaces: Bool {
        contains { $0.lines.contains { if case .resource(let resource, _) = $0.line { resource.folder != nil } else { false } } }
    }
}
