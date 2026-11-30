import FFCore
import SwiftUI

/// What is chosen in the Lightbox: a card, the Kanban board of a project card, or the terminal below that board.
struct LightboxChoice: Equatable {
    /// The card's place in the ring. 0 is the Today card.
    var index: Int
    var board = false
    /// The project's terminal. `board` is true too: the terminal is below the board.
    var terminal = false
}

extension DeckModel {
    /// Opens the Lightbox with the thing that shows now chosen.
    func openLightbox() {
        error = nil
        leavePage()
        lightbox = LightboxChoice(index: index, board: showsBoard && !bigBoard, terminal: showsTerminal)
    }

    /// The arrows in the Lightbox. Left and right stay on one level. Up and down change the level:
    /// a card of the top level, a project card, that project's board, that project's terminal.
    func moveLightbox(dx: Int, dy: Int) {
        guard var choice = lightbox else { return }
        func hasBoard(_ i: Int) -> Bool { i > 0 && board(of: cards[i - 1]) != nil }
        func hasTerminal(_ i: Int) -> Bool { hasBoard(i) && openTerminals.contains(cards[i - 1].name) }
        if dx != 0 {
            let places = level(of: choice.index)
            repeat {
                choice.index = places.lowerBound + ((choice.index - places.lowerBound + dx) % places.count + places.count) % places.count
                // On the level of the boards, a project with no board is not a place to stop. The same for the terminals.
            } while (choice.terminal ? !hasTerminal(choice.index) : choice.board && !hasBoard(choice.index)) && choice.index != lightbox?.index
        } else if dy > 0 {
            if choice.index < firstProject {
                guard firstProject < count else { return }
                choice.index = middle(ofLevelOf: firstProject)
            } else if !choice.board {
                choice.board = hasBoard(choice.index)
            } else if hasTerminal(choice.index) {
                choice.terminal = true
            }
        } else if dy < 0 {
            if choice.terminal {
                choice.terminal = false
            } else if choice.board {
                choice.board = false
            } else if choice.index >= firstProject {
                choice.index = middle(ofLevelOf: 0)
            }
        }
        lightbox = choice
    }

    /// Closes the Lightbox and goes to a card or a board: the chosen one, or the one that was clicked.
    func leaveLightbox(to choice: LightboxChoice? = nil) {
        guard let choice = choice ?? lightbox else { return }
        lightbox = nil
        go(to: choice.index)
        if choice.board { showBoard() }
        if choice.terminal { showTerminal() }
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
                        heading("Projects, with the Kanban board and the terminal of each").padding(.top, 14)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                            ForEach(model.firstProject..<model.count, id: \.self) { i in
                                VStack(spacing: 3) {
                                    tile(i)
                                    boardTile(i)
                                    terminalTile(i)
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
                Text(card?.name ?? "Today").font(.system(size: 17, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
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
        .accessibilityLabel("\(card?.name ?? "Today"), \(card?.kind(jobs: model.jobs).rawValue ?? "Built in") card")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// The Kanban board below a project card, small: its columns with the number of tasks in each.
    @ViewBuilder
    private func boardTile(_ i: Int) -> some View {
        let card = model.cards[i - 1]
        if let board = model.board(of: card) {
            let chosen = model.lightbox == LightboxChoice(index: i, board: true)
            Button {
                model.leaveLightbox(to: LightboxChoice(index: i, board: true))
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

    /// The terminal below a project's board, when the owner opened one. A project with no terminal has no tile.
    @ViewBuilder
    private func terminalTile(_ i: Int) -> some View {
        let card = model.cards[i - 1]
        if model.openTerminals.contains(card.name), model.board(of: card) != nil {
            let choice = LightboxChoice(index: i, board: true, terminal: true)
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
}
