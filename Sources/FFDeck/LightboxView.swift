import FFCore
import SwiftUI

/// What is chosen in the Lightbox: a card, or for a project card its application card or one of its apps.
struct LightboxChoice: Equatable {
    /// The card's place in the ring. 0 is the Today card.
    var index: Int
    /// Nil is the card itself.
    var below: Below?
}

extension DeckModel {
    /// Opens the Lightbox with the thing that shows now chosen.
    func openLightbox() {
        error = nil
        leavePage()
        // The Big Board has no place in the Lightbox: the card under it is chosen.
        lightbox = LightboxChoice(index: index, below: bigBoard ? nil : below)
    }

    /// An app of a project card is there to go to: the board when the project has one, the terminal when a shell
    /// runs, the web card when it has a tab, a real app when the Deck holds the project's window of it.
    func isThere(_ app: DeckApp, of card: ProjectCard) -> Bool {
        switch app {
        case .board: board(of: card) != nil
        case .terminal: openTerminals.contains(card.name)
        case .web: linkTabs[card.name] != nil
        // The watch of the window and the end of its app keep the list right. No question to the app here: this
        // runs each time the Lightbox draws.
        case .real(let name): heldWindows[windowKey(card, name)] != nil
        }
    }

    /// What the Lightbox shows for the card at place `i`, from the top down: the card, then for a project its
    /// application card and its apps in the order left, down, right, each app only when it is there.
    private func lightboxStack(_ i: Int) -> [LightboxChoice] {
        let stack = [LightboxChoice(index: i)]
        guard i > 0, cards[i - 1].isProject else { return stack }
        let card = cards[i - 1]
        return stack + [LightboxChoice(index: i, below: .card)]
            + layout(of: card).ordered.filter { isThere($0, of: card) }.map { LightboxChoice(index: i, below: .app($0)) }
    }

    /// The arrows in the Lightbox. Left and right stay on one level, and stop only where that level has something.
    /// Up and down go through what one card has: a card of the top level, then a project card and what is under it.
    func moveLightbox(dx: Int, dy: Int) {
        guard var choice = lightbox else { return }
        if dx != 0 {
            let places = level(of: choice.index), start = choice.index
            repeat {
                choice.index = places.lowerBound + ((choice.index - places.lowerBound + dx) % places.count + places.count) % places.count
            } while !lightboxStack(choice.index).contains(choice) && choice.index != start
        } else {
            let stack = lightboxStack(choice.index), place = stack.firstIndex(of: choice) ?? 0
            if dy > 0, place + 1 < stack.count {
                choice = stack[place + 1]
            } else if dy < 0, place > 0 {
                choice = stack[place - 1]
            } else if dy > 0, choice.index < firstProject, firstProject < count {
                choice = LightboxChoice(index: middle(ofLevelOf: firstProject))
            } else if dy < 0, choice.index >= firstProject {
                choice = LightboxChoice(index: middle(ofLevelOf: 0))
            }
        }
        lightbox = choice
    }

    /// Closes the Lightbox and goes to a card or a board: the chosen one, or the one that was clicked.
    func leaveLightbox(to choice: LightboxChoice? = nil) {
        guard let choice = choice ?? lightbox else { return }
        lightbox = nil
        go(to: choice.index)
        if let below = choice.below { enter(below) }
    }
}

/// The Lightbox: every card of the three levels, small, at one time. A click goes to a card or a board.
struct LightboxView: View {
    @Environment(DeckModel.self) private var model
    private let columns = [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 14, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    heading("Cards")
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                        ForEach(0..<model.firstProject, id: \.self) { tile($0) }
                    }
                    if model.firstProject < model.count {
                        heading("Projects, with the applications of each").padding(.top, 14)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                            ForEach(model.firstProject..<model.count, id: \.self) { i in
                                VStack(spacing: 3) {
                                    tile(i)
                                    applicationsTile(i)
                                    // The apps in the order of their positions: left, down, right.
                                    ForEach(model.layout(of: model.cards[i - 1]).ordered, id: \.self) { app in
                                        switch app {
                                        case .board: boardTile(i)
                                        case .terminal: terminalTile(i)
                                        case .web: linksTile(i)
                                        case .real(let name): windowTile(i, name)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Text("← → ↑ ↓ choose     ⏎ go     click a card to go to it     L or esc close")
                .font(.system(size: 14))
                .opacity(0.6)
        }
        // The Theme menu is in the top left corner, so the cards start below it.
        .padding(.horizontal, 44)
        .padding(.top, 76)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func heading(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 13, weight: .semibold)).tracking(1.5).opacity(0.7)
    }

    /// One card, small: its art, its type and its name.
    private func tile(_ i: Int) -> some View {
        let card = i == 0 ? nil : model.cards[i - 1]
        let chosen = model.lightbox == LightboxChoice(index: i)
        return Button {
            model.leaveLightbox(to: LightboxChoice(index: i))
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(card?.kind(jobs: model.jobs).rawValue ?? "Built in").font(.system(size: 11, weight: .semibold)).opacity(0.75)
                Text(card?.name ?? CardView.firstCardName).font(.system(size: 17, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let updated = card?.property("updated") { Text("Updated \(updated)").font(.system(size: 11)).opacity(0.7).lineLimit(1) }
                if card?.property("status") == "paused" { Text("Paused").font(.system(size: 11)).opacity(0.7) }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: 104)
            .background {
                // The card's art is made for a whole screen. Drawn four times as large and then made small, it looks the same.
                GeometryReader { geo in
                    art(for: card, in: model)
                        .frame(width: geo.size.width * 4, height: geo.size.height * 4)
                        .scaleEffect(0.25, anchor: .topLeading)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
                .overlay(Color.black.opacity(0.45))
            }
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: chosen ? 3 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(card?.name ?? CardView.firstCardName), \(card?.kind(jobs: model.jobs).rawValue ?? "Built in") card")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// The Kanban board below a project card, small: its columns with the number of tasks in each.
    @ViewBuilder
    private func boardTile(_ i: Int) -> some View {
        let card = model.cards[i - 1]
        if let board = model.board(of: card) {
            let chosen = model.lightbox == LightboxChoice(index: i, below: .app(.board))
            Button {
                model.leaveLightbox(to: LightboxChoice(index: i, below: .app(.board)))
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "rectangle.split.3x1").accessibilityHidden(true)
                    Text(model.columns(of: board).map { "\($0.name) \($0.total)" }.joined(separator: "  ·  ")).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(.white.opacity(0.14), in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white, lineWidth: chosen ? 3 : 0))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Kanban board of \(card.name)")
            .accessibilityAddTraits(chosen ? .isSelected : [])
        } else {
            Text("No board").font(.system(size: 11)).opacity(0.35).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(height: 40)
        }
    }

    /// The web card of a project's links, when the owner opened one. A project with none has no tile.
    @ViewBuilder
    private func linksTile(_ i: Int) -> some View {
        let card = model.cards[i - 1]
        if let tabs = model.linkTabs[card.name] {
            let choice = LightboxChoice(index: i, below: .app(.web))
            let chosen = model.lightbox == choice
            Button {
                model.leaveLightbox(to: choice)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "globe").accessibilityHidden(true)
                    Text(tabs.count == 1 ? "Links  ·  1 page" : "Links  ·  \(tabs.count) pages")
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(Color(white: 0.1), in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white, lineWidth: chosen ? 3 : 0))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Links of \(card.name), as web pages")
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }

    /// A project's application card, small. Every project has one.
    @ViewBuilder
    private func applicationsTile(_ i: Int) -> some View {
        let card = model.cards[i - 1]
        if card.isProject {
            let choice = LightboxChoice(index: i, below: .card)
            let chosen = model.lightbox == choice
            Button {
                model.leaveLightbox(to: choice)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.grid.2x2").accessibilityHidden(true)
                    Text("Applications")
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(Color(white: 0.1), in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white, lineWidth: chosen ? 3 : 0))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Applications of \(card.name)")
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }

    /// A project's terminal, when the owner opened one. A project with no terminal has no tile.
    @ViewBuilder
    private func terminalTile(_ i: Int) -> some View {
        let card = model.cards[i - 1]
        if model.openTerminals.contains(card.name) {
            let choice = LightboxChoice(index: i, below: .app(.terminal))
            let chosen = model.lightbox == choice
            Button {
                model.leaveLightbox(to: choice)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "terminal").accessibilityHidden(true)
                    let tabs = model.terminals[card.name]?.count ?? 1
                    Text(tabs == 1 ? "Terminal" : "Terminal  ·  \(tabs) tabs")
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(Color(white: 0.1), in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white, lineWidth: chosen ? 3 : 0))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Terminal of \(card.name)")
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }

    /// The project's window of a real app, while the Deck holds it.
    @ViewBuilder
    private func windowTile(_ i: Int, _ app: String) -> some View {
        let card = model.cards[i - 1]
        if model.isThere(.real(app), of: card) {
            let choice = LightboxChoice(index: i, below: .app(.real(app)))
            let chosen = model.lightbox == choice
            Button {
                model.leaveLightbox(to: choice)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "macwindow").accessibilityHidden(true)
                    Text(app)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(Color(white: 0.1), in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white, lineWidth: chosen ? 3 : 0))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(app) window of \(card.name)")
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }
}
