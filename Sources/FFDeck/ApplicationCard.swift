import AppKit
import FFCore
import SwiftUI

// Each project card has an application card one step below it. The application card has three positions: left,
// right and down. Each holds one app: the project's Kanban board, its terminal, or the web card of its links.
// The owner's file `Applications/<Project name>.md` says which app is where; see `ApplicationLayout` in FFCore.

extension DeckModel {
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
        }
    }

    /// What shows gives the keys back to the Deck, and every panel of a board closes. The shells and the loaded
    /// pages stay: a move between the cards never ends them.
    func settle() {
        leavePage()
        if showsTerminal, let view = card.flatMap({ terminal(of: $0.name) })?.view { view.window?.makeFirstResponder(nil) }
        hideBoard()
    }
}
