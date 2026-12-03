import AppKit
import FFCore
import SwiftUI

// Each project card has an application card one step below it. The application card has three positions: left,
// right and down. Each holds one app: the project's Kanban board, its terminal, or the web card of its links.
// The owner's file `Applications/<Project name>.md` says which app is where; see `ApplicationLayout` in FFCore.

extension DeckModel {
    /// A thing shows in place of the cards: what is below the middle project card, or the Big Board.
    var coversCards: Bool { below != nil || bigBoard }

    /// A Shift-arrow on a project card, on its application card, or in one of its apps.
    func move(below move: BelowMove) {
        guard let card, card.isProject else { return }
        let next = layout(of: card).place(after: move, from: below)
        guard next != below else { return }
        error = nil
        enter(next)
    }

    /// Shows a place below the middle project card: its application card, or one app. Nil shows the project card again.
    /// An app that cannot show leaves the owner on the application card, with the reason.
    func enter(_ place: Below?) {
        guard let card, card.isProject else { return }
        switch place {
        case nil:
            settle()
            below = nil
        case .card:
            settle()
            below = .card
            row = min(row, max(rows.count - 1, 0))
        case .app(.board): showBoard()
        case .app(.terminal): showTerminal()
        case .app(.web): showWeb()
        // A real app: its window shows in the card's place. See WindowCard.swift.
        case .app(let app): showWindow(app)
        }
    }

    /// What shows gives the keys back to the Deck, and every panel of a board closes. The shells and the loaded
    /// pages stay: a move between the cards never ends them.
    func settle() {
        if showsWindow { leaveWindow() }
        leavePage()
        if showsTerminal, let view = card.flatMap({ terminal(of: $0.name) })?.view { view.window?.makeFirstResponder(nil) }
        hideBoard()
    }
}

/// A project's application card. It looks like the project's card. Its text is the owner's application file, and
/// its last lines show the three positions with the app in each.
struct ApplicationCard: View {
    @Environment(DeckModel.self) private var model
    let card: ProjectCard

    var body: some View {
        let layout = model.layout(of: card)
        let shows = model.below == .card
        ZStack {
            let art = art(for: card, in: model)
            art
            Color.black.opacity(art.image == nil ? 0.5 : 0.7)
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                Text(layout.apps.count == 1 ? "1 APP" : "\(layout.apps.count) APPS")
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(2)
                    .opacity(0.7)
                Text(card.name)
                    .font(.system(size: 40, weight: .semibold))
                    .lineLimit(1)
                DetailView(groups: model.applicationGroups, twoColumns: false, allFromClaude: false, fromScript: false, canRun: false, isHero: shows, showsKeys: false)
                // What is wrong in the owner's file: a word the Deck does not know, an app in two positions.
                ForEach(layout.messages, id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 15))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.red.opacity(0.75), in: .rect(cornerRadius: 8))
                }
                HStack(spacing: 12) {
                    position(.left, layout).frame(maxWidth: .infinity, alignment: .leading)
                    position(.down, layout).frame(maxWidth: .infinity, alignment: .center)
                    position(.right, layout).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.system(size: 22, weight: .semibold))
                .padding(.top, 6)
                Text("← → ⇧↓ go to an app     ↑ ↓ choose     ⏎ open     \(model.applicationGroups.hasPlaces ? "⇧⏎ terminal     " : "")E edit     T theme     L lightbox     ⇧↑ project card     esc hide")
                    .font(.system(size: 14))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .opacity(0.6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                Text("Applications")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.2), in: .capsule)
                    .accessibilityLabel("Card type: Applications")
                Button {
                    model.editApplications()
                } label: {
                    Image(systemName: "gearshape").font(.system(size: 22)).padding(10).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Edit in Obsidian")
                .accessibilityLabel("Edit the applications of \(card.name) in Obsidian")
            }
            .padding(16)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Applications of \(card.name)")
    }

    /// One position of the line: its arrow and the name of its app. A click goes to the app. Nothing for an empty position.
    @ViewBuilder
    private func position(_ position: AppPosition, _ layout: ApplicationLayout) -> some View {
        if let app = layout.apps[position] {
            let name = Self.name(of: app) + (app == .board && model.board(of: card) == nil ? ": none yet" : "")
            Button {
                model.enter(.app(app))
            } label: {
                Text(position == .left ? "←  \(name)" : position == .down ? "↓  \(name)" : "\(name)  →").contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(name), \(position.rawValue)")
        }
    }

    static func name(of app: DeckApp) -> String {
        switch app {
        case .board: "Board"
        case .terminal: "Terminal"
        case .web: "Web"
        case .real(let name): name
        }
    }
}
