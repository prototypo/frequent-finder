import FFCore
import SwiftUI

private let glide = Animation.timingCurve(0.16, 0.84, 0.26, 1, duration: 0.28)

/// The whole overlay: one big card in the middle, a dim one on each side, and the middle card's colours behind.
struct RootView: View {
    @Environment(DeckModel.self) private var model

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width, height = geo.size.height
            // "" is the Scheduled card; a note cannot have an empty name.
            let names = [""] + model.cards.map(\.name)
            ZStack {
                Color.black
                art(for: model.card)
                    .scaleEffect(1.4)
                    .blur(radius: 80)
                    .opacity(0.6)
                    .id(model.index)
                    .transition(.opacity)
                ForEach(Array(names.enumerated()), id: \.element) { i, _ in
                    let slot = slot(of: i)
                    // Only the middle card and its neighbours are built; the next ones out stay ready, unseen.
                    if abs(slot) <= 2 {
                        CardView(card: i == 0 ? nil : model.cards[i - 1], isHero: slot == 0)
                            .frame(width: width * 0.68, height: height * 0.74)
                            .clipShape(.rect(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.5), radius: 40, x: 16, y: 30)
                            .saturation(slot == 0 ? 1 : 0.86)
                            .brightness(slot == 0 ? 0 : -0.18)
                            .opacity(model.showsBoard ? 0 : slot == 0 ? 1 : abs(slot) == 1 ? 0.7 : 0)
                            .scaleEffect(slot == 0 ? 1 : 0.8)
                            .rotation3DEffect(.degrees(Double(-4 * slot)), axis: (0, 1, 0))
                            // The cards go up and out when the board comes up from below.
                            .offset(x: CGFloat(slot) * width * 0.42, y: model.showsBoard ? -height * 0.5 : 0)
                            .zIndex(slot == 0 ? 1 : 0)
                            .onTapGesture { model.tap(i) }
                    }
                }
                if let board = model.board {
                    // A tab below the middle card: the card's Kanban board is "under" it.
                    BoardTab(board: board)
                        .frame(width: width * 0.5)
                        .offset(y: height * 0.37 + BoardTab.height / 2)
                        .opacity(model.showsBoard ? 0 : 1)
                        .id(model.index)
                        .transition(.opacity)
                    // The board itself waits below the screen and comes up in place of the cards.
                    BoardCard(name: model.card?.name ?? "", board: board, art: art(for: model.card))
                        .frame(width: width * 0.86, height: height * 0.8)
                        .clipShape(.rect(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.5), radius: 40, x: 16, y: 30)
                        .offset(y: model.showsBoard ? 0 : height)
                        .opacity(model.showsBoard ? 1 : 0)
                        .zIndex(3)
                        .id("board \(model.index)")
                }
                if !model.themes.isEmpty {
                    // In the top strip of the screen, which no card covers.
                    HStack(spacing: 8) {
                        Text("Theme").opacity(0.7)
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
                    .zIndex(2)
                }
                if let error = model.error {
                    Text(error)
                        .font(.title3)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.red.opacity(0.85), in: .capsule)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, height * 0.05)
                }
            }
            .animation(glide, value: model.index)
            .animation(glide, value: model.showsBoard)
            .gesture(DragGesture(minimumDistance: 40).onEnded { drag in
                if abs(drag.translation.width) > 52 { model.step(drag.translation.width < 0 ? 1 : -1) }
            })
        }
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .environment(\.openURL, OpenURLAction { url in
            model.openLink(url)
            return .handled
        })
    }

    /// How many places card `i` is from the middle, the short way round the ring.
    private func slot(of i: Int) -> Int {
        let distance = ((i - model.index) % model.count + model.count) % model.count
        return distance > model.count / 2 ? distance - model.count : distance
    }
}

@MainActor
private func art(for card: ProjectCard?, in model: DeckModel) -> CardArt {
    CardArt(name: card?.name ?? "Scheduled", symbol: symbolName(for: card), image: card.flatMap { model.art[$0.name] })
}

extension RootView {
    fileprivate func art(for card: ProjectCard?) -> CardArt { FrequentFinderDeck.art(for: card, in: model) }
}

/// The sign below a card that it has a Kanban board: the board's columns with their task counts.
/// A click, or shift-down, shows the board.
struct BoardTab: View {
    @Environment(DeckModel.self) private var model
    let board: Kanban.Board

    static let height: CGFloat = 46

    var body: some View {
        Button {
            model.showBoard()
        } label: {
            HStack(spacing: 18) {
                Label("Kanban board", systemImage: "rectangle.split.3x1").fontWeight(.semibold)
                ForEach(Array(board.columns.enumerated()), id: \.offset) { _, column in
                    Text("\(column.name) \(column.tasks.count)").opacity(0.75).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text("⇧↓ show").opacity(0.6).fixedSize()
            }
            .font(.system(size: 15))
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .background(.white.opacity(0.14), in: .rect(bottomLeadingRadius: 14, bottomTrailingRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show the Kanban board. " + board.columns.map { "\($0.name): \($0.tasks.count)" }.joined(separator: ", "))
    }
}

/// A project's Kanban board as one wide card: its columns side by side, each with its tasks. Read only;
/// Return opens the board in OpenPMTools, where tasks are changed.
struct BoardCard: View {
    let name: String
    let board: Kanban.Board
    let art: CardArt

    var body: some View {
        ZStack {
            art
            Color.black.opacity(0.75)
            VStack(alignment: .leading, spacing: 14) {
                Text("KANBAN BOARD").font(.system(size: 15, weight: .semibold)).tracking(2).opacity(0.7)
                Text(name).font(.system(size: 40, weight: .semibold)).lineLimit(1)
                HStack(alignment: .top, spacing: 16) {
                    ForEach(Array(board.columns.enumerated()), id: \.offset) { _, column in
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(column.name.uppercased())  \(column.tasks.count)")
                                .font(.system(size: 13, weight: .semibold))
                                .tracking(1.5)
                                .opacity(0.65)
                                .lineLimit(1)
                            ScrollView {
                                // Lazy: a "Done" column can have more than a hundred tasks.
                                LazyVStack(alignment: .leading, spacing: 8) {
                                    if column.tasks.isEmpty { Text("No tasks").font(.system(size: 15)).opacity(0.5) }
                                    ForEach(Array(column.tasks.enumerated()), id: \.offset) { _, task in
                                        TaskTile(task: task)
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(.white.opacity(0.08), in: .rect(cornerRadius: 14))
                    }
                }
                Text("⇧↑ card     ← → project     ⏎ open in OpenPMTools     esc back")
                    .font(.system(size: 14))
                    .opacity(0.6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(36)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Kanban board of \(name)")
    }
}

/// One task on the board: its title, then its priority and due day when it has them, then the start of its notes.
struct TaskTile: View {
    let task: Kanban.Task

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title).font(.system(size: 16, weight: .medium)).lineLimit(3)
            if !facts.isEmpty { Text(facts).font(.system(size: 12, weight: .semibold)).opacity(0.8) }
            if let notes = task.notes, !notes.isEmpty {
                Text(notes).font(.system(size: 13)).opacity(0.6).lineLimit(2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.1), in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    /// "High priority  ·  Due 30 Nov": words, not colour, say what matters.
    private var facts: String {
        let due = task.due.flatMap { try? Date($0, strategy: .iso8601.year().month().day()) }
            .map { "Due \($0.formatted(.dateTime.day().month(.abbreviated)))" }
        return [task.priority.map { "\($0.capitalized) priority" }, due].compactMap { $0 }.joined(separator: "  ·  ")
    }
}

/// One card, always filled with its project. `card` is nil for the Scheduled card.
struct CardView: View {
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
                Text(card?.name ?? "Scheduled")
                    .font(.system(size: 40, weight: .semibold))
                    .lineLimit(1)
                if card == nil {
                    AgendaView(items: model.agenda)
                } else {
                    // A side card shows its project but takes no clicks: a click there brings it to the middle.
                    DetailView(groups: model.groups(of: card), twoColumns: card?.property("columns") == "2", allFromClaude: card?.human == nil, isHero: isHero).allowsHitTesting(isHero)
                }
            }
            .padding(44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay(alignment: .topTrailing) {
            Button {
                model.edit(card)
            } label: {
                Image(systemName: "gearshape").font(.system(size: 22)).padding(10).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Edit in Obsidian")
            .accessibilityLabel("Edit \(card?.name ?? "Scheduled") in Obsidian")
            .padding(16)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(card?.name ?? "Scheduled")
    }

    private var eyebrow: String {
        guard let card else {
            return "\(NSFullUserName())  ·  \(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))".uppercased()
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
    let isHero: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollViewReader { proxy in
                ScrollView {
                    if twoColumns, groups.count > 1 {
                        HStack(alignment: .top, spacing: 36) {
                            column(groups[..<split])
                            column(groups[split...])
                        }
                    } else {
                        column(groups[...])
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
            HStack(spacing: 16) {
                if allFromClaude { fromClaude }
                Spacer()
                Text("← → project     ↑ ↓ choose     ⏎ open     E edit     T theme     esc hide")
                    .font(.system(size: 14))
                    .opacity(isHero ? 0.6 : 0)
            }
        }
        .font(.system(size: 19))
    }

    /// The first group of the right column: the left column takes groups until it has half of the lines.
    private var split: Int {
        let total = groups.map(\.lines.count).reduce(0, +)
        var seen = 0
        let half = groups.firstIndex { group in
            seen += group.lines.count
            return seen * 2 >= total
        }
        return min(groups.count - 1, (half ?? 0) + 1)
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
            if self.groups.isEmpty { Text("Nothing here yet. Use the gear to add items in Obsidian.").opacity(0.8) }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text(group.title.uppercased()).tracking(1.5).opacity(0.65)
                        if group.fromClaude, !allFromClaude { fromClaude }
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
            RowView(label: inline(resource.label), detail: resource.detail.isEmpty ? nil : inline(resource.detail), kind: resource.kind, showsSymbol: symbols, isSelected: isHero && row == model.row, git: model.git[resource.location])
                .padding(.leading, CGFloat(indent) * 24)
                // Text, not the bare number: the groups and lines around it already use numbers as their
                // identity, and the scroll view would go to one of those instead.
                .id("row \(row)")
                .onTapGesture {
                    model.row = row
                    model.activate()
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
    let kind: Resource.Kind
    let showsSymbol: Bool
    let isSelected: Bool
    let git: GitStatus?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if showsSymbol { Image(systemName: symbol).frame(width: 26).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 4) {
                // Three lines, so a headline can be read. The middle goes first: the end of a file name says the most.
                Text(label).fontWeight(detail == nil ? .regular : .medium).lineLimit(3).truncationMode(.middle)
                if let detail { Text(detail).font(.system(size: 14)).opacity(0.65).lineLimit(1) }
            }
            Spacer()
            if let git {
                // Words and marks, not colour alone, say what state the repository is in.
                Text([git.branch, git.isDirty ? "● \(git.changes) changed" : "✓ clean", git.syncSummary].filter { !$0.isEmpty }.joined(separator: "   "))
                    .font(.system(size: 15))
                    .opacity(0.75)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(.white.opacity(isSelected ? 0.2 : 0), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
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
