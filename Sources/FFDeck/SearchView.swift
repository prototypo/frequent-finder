import PMTCore
import SwiftUI

/// One task that the search found, ready to show.
struct SearchHit: Identifiable {
    let id: String
    let title: String
    let notes: String?
    let project: UUID
    /// The name of the project's card, or nil when the project has no card in the Deck.
    let card: String?
    /// "Doing", or "Done 12 Nov" for a finished task.
    let place: String
    let isDone: Bool
}

extension DeckModel {
    /// The search shows this many tasks at most. More letters make the list shorter.
    static let hitsShown = 40

    /// The tasks on all boards with the search text in their title or notes: open tasks first, then finished
    /// ones, newest first. This is the core's search, the one `pmt search --done` uses.
    var searchHits: [SearchHit] {
        guard let text = searchText else { return [] }
        let names = Dictionary(projectIDs.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
        return boardsFile.search(text, includeDone: true).prefix(Self.hitsShown).map { found in
            SearchHit(id: found.card.id, title: found.card.title, notes: found.card.notes, project: found.project,
                      card: names[found.project],
                      place: found.column ?? "Done \((found.done ?? .now).formatted(.dateTime.day().month(.abbreviated).year()))",
                      isDone: found.column == nil)
        }
    }

    func openSearch() {
        error = nil
        searchText = ""
        searchChoice = 0
        restoringHit = nil
    }

    func closeSearch() {
        searchText = nil
        restoringHit = nil
    }

    func chooseHit(_ by: Int) {
        searchChoice = min(max(searchChoice + by, 0), max(searchHits.count - 1, 0))
        restoringHit = nil
    }

    /// Goes to the chosen task on its board. A finished task comes back to the board first, after a second Return.
    func openHit() {
        let hits = searchHits
        guard !hits.isEmpty else { return }
        let hit = hits[min(searchChoice, hits.count - 1)]
        guard let name = hit.card, let i = cards.firstIndex(where: { $0.name == name }) else {
            error = "The project of this task has no card in the Deck."
            return
        }
        if hit.isDone {
            guard restoringHit == hit.id else {
                restoringHit = hit.id
                return
            }
            guard change({ try $0.restoreCard(hit.id) }) else { return }
        }
        closeSearch()
        step(i + 1 - index)
        showBoard()
        taskSelection = hit.id
    }
}

/// The search panel: a field, and the tasks it finds on all boards. The arrows choose; Return goes to the task.
struct SearchView: View {
    @Environment(DeckModel.self) private var model
    @FocusState private var typing: Bool

    var body: some View {
        let hits = model.searchHits
        VStack(alignment: .leading, spacing: 12) {
            TextField("Search the tasks of all boards", text: Binding(get: { model.searchText ?? "" }, set: {
                // Only while the search is open; a field that closes writes its text one more time.
                if model.searchText != nil, model.searchText != $0 {
                    model.searchText = $0
                    model.searchChoice = 0
                    model.restoringHit = nil
                }
            }))
            .textFieldStyle(.plain)
            .font(.system(size: 20, weight: .medium))
            .padding(12)
            .background(.white.opacity(0.14), in: .rect(cornerRadius: 10))
            .focused($typing)
            .onAppear { typing = true }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(hits.enumerated()), id: \.element.id) { i, hit in
                            row(hit, isChosen: i == model.searchChoice)
                                .id(hit.id)
                                .onTapGesture { model.searchChoice = i }
                        }
                    }
                }
                .onChange(of: model.searchChoice) { _, i in
                    if hits.indices.contains(i) { withAnimation(glide) { proxy.scrollTo(hits[i].id) } }
                }
            }
            .frame(maxHeight: 520)
            Text(status(hits)).font(.system(size: 13)).opacity(0.7)
        }
        .font(.system(size: 15))
        .padding(22)
        .frame(width: 700)
        .background(Color(white: 0.12), in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)) }
        .shadow(color: .black.opacity(0.6), radius: 30, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search tasks")
    }

    private func row(_ hit: SearchHit, isChosen: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(hit.title).font(.system(size: 16, weight: .medium)).lineLimit(2)
            Text("\(hit.card ?? "No card")  ·  \(hit.place)").font(.system(size: 12, weight: .semibold)).opacity(0.8)
            if let notes = hit.notes, !notes.isEmpty { Text(notes).font(.system(size: 13)).opacity(0.6).lineLimit(isChosen ? 6 : 1) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(isChosen ? 0.24 : 0.08), in: .rect(cornerRadius: 8))
        .overlay { if isChosen { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.7), lineWidth: 1.5) } }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func status(_ hits: [SearchHit]) -> String {
        if let error = model.error { return error }
        if (model.searchText ?? "").trimmingCharacters(in: .whitespaces).isEmpty { return "Type a word from a task's title or notes.     esc close" }
        if hits.isEmpty { return "No task has these words.     esc close" }
        if hits.indices.contains(model.searchChoice), hits[model.searchChoice].id == model.restoringHit {
            return "This task is finished. Press ⏎ again to bring it back to its board. Any other key leaves it."
        }
        let count = hits.count == DeckModel.hitsShown ? "The first \(hits.count) tasks" : hits.count == 1 ? "1 task" : "\(hits.count) tasks"
        return "\(count)     ↑ ↓ choose     ⏎ go to the task     esc close"
    }
}
